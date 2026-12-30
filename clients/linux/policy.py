"""Official main-frame destinations and strict editor/login boundaries."""
import re
from urllib.parse import urlsplit

SITES = {
    "openreview": ("OpenReview", "https://openreview.net/"),
    "ieee": ("IEEE", "https://publishingportal.ieee.org/app/dashboard"),
    "springer": ("Springer Nature", "https://link.springernature.com/home/"),
    "taylor": ("Taylor & Francis", "https://rp.tandfonline.com/dashboard/"),
    "wiley": ("Wiley", "https://authors.wiley.com/dashboard"),
    "frontiers": ("Frontiers", "https://www.frontiersin.org/my-frontiers/overview"),
    "cmt": ("CMT", "https://cmt3.research.microsoft.com/"),
    "bmj": ("BMJ", "https://whereismypaper.bmj.com/"),
    "elsevier-cn": ("Elsevier", "https://webapps.elsevier.cn/st-wechat/manuscript-query"),
}
HOME = dict(SITES.values())
HOME["ScholarOne"] = "https://mc.manuscriptcentral.com/"
PASSWORDS = set(HOME) - {"BMJ", "Elsevier", "ScholarOne"}
HOSTS = {k: urlsplit(url).hostname for k, url in HOME.items()}
EM = "www.editorialmanager.com"
SSO = {"usermanagement.chronoshub.tech", "auth.submission.researchexchange.com",
       "ieee.submission.researchexchange.com", "ieee-rex.scienceconnect.io", "scienceconnect.io"}


def account(key):
    name, sep, token = key.partition("~")
    return name in PASSWORDS and (not sep or bool(re.fullmatch("[a-f0-9]{32}", token)))


def bmj(article):
    if not article or (len(article) <= 80 and re.fullmatch(r"(?=.*[0-9])[a-zA-Z0-9]+(?:[-._][a-zA-Z0-9]+)+", article)):
        return HOME["BMJ"] + "manuscript-details" + ("/" + article if article else "")
    raise ValueError("article")


def elsevier(identifier):
    if not identifier:
        return HOME["Elsevier"]
    if not re.fullmatch("[a-zA-Z0-9_-]{1,160}", identifier):
        raise ValueError("identifier")
    return "https://webapps.elsevier.cn/st-wechat/manuscript-status?id=" + identifier


def destination(route):
    if re.fullmatch("scholarone/[a-z0-9][a-z0-9_-]{0,63}", route):
        return "ScholarOne", HOME["ScholarOne"] + route.split("/")[1]
    if route in SITES:
        return SITES[route]
    if re.fullmatch("elsevier-em/[a-z0-9][a-z0-9_-]{0,63}", route):
        return "Elsevier", "https://" + EM + "/" + route.split("/")[1] + "/"
    if route.startswith("elsevier-cn/"):
        return "Elsevier", elsevier(route.split("/", 1)[1])
    raise ValueError("route")


def page(url):
    try:
        if not url or any(ord(c) <= 32 or c == "\\" for c in url):
            return None
        u = urlsplit(url)
        if u.scheme == "https" and u.hostname and u.netloc.lower() in (u.hostname, u.hostname + ":443"):
            return u
    except ValueError:
        pass
    return None


def allowed(name, url, interactive=False, em=False):
    u = page(url)
    if not u:
        return False
    h, p = u.hostname, u.path
    if name == "Elsevier":
        if em:
            return h in (EM, "id.elsevier.com", "auth.elsevier.com")
        return h == HOSTS[name] and p in ("/st-wechat/manuscript-status", "/st-wechat/manuscript-query")
    if h == HOSTS.get(name):
        return True
    if interactive and name in ("Wiley", "Taylor & Francis", "Frontiers", "BMJ") and h == "orcid.org":
        return True
    if name == "IEEE":
        return h.endswith(".ieee.org") or h == "ieee.org" or h in SSO
    if name == "Springer Nature":
        return h in ("my-profile.springernature.com", "idp.springernature.com")
    if name == "Taylor & Francis":
        return (h == "accounts.taylorfrancis.com" or
                h == "new-api.taylorfrancis.com" and (p == "/user-auth/authorize" or
                    p == "/user-auth/callback" or p.startswith("/user-auth/callback/")) or
                h == "api.taylorfrancis.com" and (p == "/v2/auth/user/auth/authorize" or interactive and
                    p in ("/v2/auth/user/auth/orcid", "/v2/auth/user/auth/orcid/callback")))
    if name == "Wiley":
        return h == "wiley.scienceconnect.io" or (interactive and h == "scienceconnect.io" and
                p in ("/api/oauth/2/orcid/start", "/api/oauth/2/orcid/callback",
                      "/proxy/api/oauth/2/orcid/start", "/proxy/api/oauth/2/orcid/callback"))
    return False


def readable(name, url, em=False):
    if not allowed(name, url, em=em):
        return False
    host = page(url).hostname
    return host == (EM if em else HOSTS[name]) or (
        name == "Springer Nature" and host == "my-profile.springernature.com")


def password_page(name, url):
    u = page(url)
    if not u or name not in PASSWORDS or not allowed(name, url):
        return False
    host, path = u.hostname, u.path
    if name == "Taylor & Francis":
        return host == "accounts.taylorfrancis.com" and path in ("/identity", "/identity/") and u.fragment.split("?")[0] == "/login"
    if name == "Springer Nature":
        return host == "idp.springernature.com" and path in (
            "/auth/personal", "/auth/personal/springernature",
            "/auth/personal/springernature/login", "/auth/personal/springernature/password")
    return (host, path) == {
        "OpenReview": ("openreview.net", "/login"),
        "IEEE": ("services10.ieee.org", "/idp/SSO.saml2"),
        "Wiley": ("wiley.scienceconnect.io", "/login"),
        "Frontiers": ("www.frontiersin.org", "/people/login"),
        "CMT": ("cmt3.research.microsoft.com", "/User/Login"),
    }[name] and not u.fragment


class Batch:
    """One CMT sync. Never commit a partial, redirected or unbounded list."""
    def __init__(self):
        self.expected = None
        self.todo = []
        self.rows = []

    def accept(self, data):
        if "sites" in data:
            sites = data["sites"]
            if self.expected or not isinstance(sites, list) or not 0 < len(sites) <= 100:
                raise ValueError("sites")
            seen = set()
            for site in sites:
                if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}", site):
                    raise ValueError("site")
                if site.lower() not in seen:
                    self.todo.append(site)
                    seen.add(site.lower())
        else:
            if self.expected and data.get("site", "").lower() != self.expected.lower():
                raise ValueError("unexpected site")
            if not isinstance(data.get("rows"), list) or len(data["rows"]) + len(self.rows) > 5000:
                raise ValueError("rows")
            self.rows.extend(data["rows"])
        if self.todo:
            self.expected = self.todo.pop(0)
            return HOME["CMT"] + self.expected + "/"
