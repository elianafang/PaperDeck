"""WebKitGTK official pages. Only the packaged dashboard registers a native bridge."""
import json
import re
import time
import uuid
from collections import deque
from urllib.parse import urlsplit

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import GLib, Gtk, WebKit2 as WK
import policy


def context(path):
    for child in (path, path/"data", path/"cache"):
        child.mkdir(mode=0o700, parents=True, exist_ok=True)
    manager = WK.WebsiteDataManager(base_data_directory=str(path/"data"),
                                    base_cache_directory=str(path/"cache"))
    manager.set_persistent_credential_storage_enabled(False)
    ctx = WK.WebContext.new_with_website_data_manager(manager)
    ctx.get_cookie_manager().set_persistent_storage(str(path/"session.sqlite"), WK.CookiePersistentStorage.SQLITE)
    ctx.connect("download-started", lambda _, d: d.cancel())
    return ctx


def evaluate(view, script, callback=None):
    def finish(web, pending, *_):
        result = None
        try:
            js = web.evaluate_javascript_finish(pending)
            if js.is_string():
                result = js.to_string()
        except GLib.Error:
            pass
        if callback:
            callback(result)
    view.evaluate_javascript(script, -1, None, None, None, finish, None)


def after(ms, fn, *args):
    def later():
        fn(*args)
        return False
    return GLib.timeout_add(ms, later)


class Portals:
    def __init__(self, app, root, assets):
        self.app, self.root, self.assets = app, root, assets
        self.active = None
        self.queue = deque()
        self.els = None

    def start(self, name, url, mode, ticket=None):
        if mode=="open" and self.active and self.active.interactive:
            self.active.show()
            if policy.account(name):
                same=self.active.mode=="open" and self.active.profile==name
                self.app.event(kind="portal",name=name,status="opened" if same else "busy")
            else:
                self.app.signal("notice","请先关闭已打开的官网窗口。")
            return
        if mode == "els":
            if self.els:
                self.app.elsevier(ticket, dict(kind="cancel"))
                return
            self.els = Browser(self, name, url, mode, ticket)
        else:
            self.queue.append((name, url, mode))
            self.pump()

    def pump(self):
        if self.active or not self.queue:
            return
        name, url, mode = self.queue.popleft()
        try:
            self.active = Browser(self, name, url, mode)
            if mode=="open" and policy.account(name):
                self.app.event(kind="portal",name=name,status="opened")
        except Exception:
            if mode == "sync":
                self.app.event(kind="result", name=name, reason="locked")
            elif policy.account(name):
                self.app.event(kind="portal",name=name,status="error")
            else:
                self.app.signal("notice", "无法打开官网，请检查系统密钥环和磁盘权限。")
            after(50, self.pump)

    def close(self):
        self.queue.clear()
        for item in (self.active, self.els):
            if item:
                item.close()

    def elsevier(self, op, ticket, payload):
        if op in ("terms", "privacy"):
            self.app.external(op)
        elif op == "notify":
            self.app.notify("Elsevier", payload)
        elif re.fullmatch("[a-f0-9]{32}", ticket):
            if op == "open":
                self.start("Elsevier", policy.elsevier(payload), "els", ticket)
            elif self.els and ticket == self.els.ticket:
                view = self.els
                if op == "show":
                    view.show()
                elif op == "stop":
                    view.close()
                elif op == "poll":
                    if not view.ready or not view.allow(view.web.get_uri()):
                        self.app.elsevier(ticket, dict(kind="waiting"))
                        return
                    script = (self.assets/"elsevier-step.js").read_text()
                    view.evaluate(script+"("+json.dumps(json.loads(payload))+")", view.elsevier_result)


class Browser:
    def __init__(self, owner, name, url, mode, ticket=None):
        self.owner, self.app = owner, owner.app
        self.profile, self.site = name, name.split("~")[0]
        self.start, self.mode, self.ticket = url, mode, ticket
        self.em = urlsplit(url).hostname == policy.EM
        self.done = self.ready = self.busy = self.attempted = self.identified = False
        self.generation = self.submitted = 0
        self.load_failed = False
        self.tried_home = self.retry = False
        self.interactive = mode == "open"
        self.reading = mode == "sync"
        self.pending = owner.root / (name+".pending")
        self.batch = policy.Batch() if self.site == "CMT" else None
        self.probe = (owner.assets/"probe.js").read_text().replace("__PROVIDER__", self.site)
        self.reader = (owner.assets/"reader.js").read_text().replace("__RUN_ID__", uuid.uuid4().hex)
        if self.site == "ScholarOne":
            code = urlsplit(url).path.strip("/")
            if policy.destination("scholarone/" + code)[1] != url:
                raise ValueError("journal")
            self.reader = self.reader.replace("__SCHOLAR_SITE__", code).replace("__SCHOLAR_MODE__", mode)
        self.deadline = time.monotonic() + 100
        session = self.app.vault.profile_dir(name)
        self.web = WK.WebView.new_with_context(context(owner.root / session))
        self.web.get_settings().set_enable_developer_extras(False)
        self.web.connect("permission-request", self.deny)
        self.web.connect("create", self.new_window)
        self.web.connect("decide-policy", self.decide)
        self.web.connect("load-changed", self.loaded)
        self.web.connect("load-failed", self.failed)
        self.web.connect("resource-load-started", self.resource)
        self.web.connect("web-process-terminated", lambda *_: self.fail("offline"))
        self.web.connect("script-dialog", lambda *_: not self.interactive)
        self.win = Gtk.Window(application=self.app, title="PaperDeck · "+self.site)
        self.win.set_default_size(*( (590,750) if ticket else (1120,800) ))
        self.win.connect("delete-event", self.cancel)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.win.add(box)
        bar = Gtk.Box(spacing=10, border_width=8)
        box.pack_start(bar, False, False, 0)
        self.read = Gtk.Button(label="读取投稿")
        self.read.connect("clicked", self.begin)
        self.label = Gtk.Label(xalign=0)
        self.label.set_line_wrap(True)
        if not ticket:
            back = Gtk.Button(label="返回列表")
            back.connect("clicked", lambda *_: self.navigate(self.start))
            bar.pack_start(back, False, False, 0)
            bar.pack_end(self.read, False, False, 0)
        bar.pack_start(self.label, True, True, 0)
        box.pack_start(self.web, True, True, 0)
        box.show_all()
        if self.interactive:
            self.show()
        self.navigate(url)
        if ticket:
            self.app.elsevier(ticket, dict(kind="opened"))
        else:
            GLib.timeout_add(850, self.poll)

    def show(self):
        self.interactive = True
        self.win.show_all()
        self.win.present()

    def allow(self, url):
        return policy.allowed(self.site, url, self.interactive, self.em)

    def navigate(self, url):
        if not self.allow(url):
            self.fail("manual")
            return
        self.ready = False
        self.web.load_uri(url)

    def deny(self, _, request):
        request.deny()
        return True

    def new_window(self, _, action):
        url = action.get_request().get_uri()
        if self.interactive and self.allow(url):
            after(1, self.navigate, url)

    def decide(self, _, decision, kind):
        if kind in (WK.PolicyDecisionType.NAVIGATION_ACTION, WK.PolicyDecisionType.NEW_WINDOW_ACTION):
            url = decision.get_navigation_action().get_request().get_uri()
            if not self.allow(url):
                decision.ignore()
                if not self.interactive:
                    after(1, self.fail, "manual")
                else:
                    self.label.set_text("仅允许访问当前投稿平台及授权页面")
                return True
        return False

    def resource(self, _, resource, request):
        resource.connect("notify::response", self.response)

    def response(self, resource, _):
        if self.done:
            return
        r = resource.get_response()
        if not r or not self.allow(r.get_uri()):
            return
        if r.get_status_code() == 429:
            secs = r.get_http_headers().get_one("Retry-After") or ""
            self.fail("limit", secs)
        if r.get_status_code() == 503 and self.site == "Springer Nature" and r.get_uri() == self.start:
            if not self.retry and not self.attempted:
                self.retry = True
                after(10, self.navigate, "https://my-profile.springernature.com/")
            else:
                self.fail("unavailable")

    def loaded(self, web, event):
        if self.done:
            return
        if event == WK.LoadEvent.STARTED:
            self.generation += 1
            self.load_failed = False
        if self.load_failed:
            return
        url = web.get_uri()
        self.ready = event == WK.LoadEvent.FINISHED and self.allow(url)
        self.read.set_sensitive(self.ready and policy.readable(self.site,url,self.em))
        host=urlsplit(url or "").hostname or self.site
        self.label.set_text(host+(" · 登录后点「读取投稿」" if self.mode=="open" and policy.account(self.profile) else ""))

    def failed(self, _, event, url, error):
        if error.matches(WK.network_error_quark(), WK.NetworkError.CANCELLED):
            return True
        if self.done:
            return True
        self.load_failed = True
        self.ready = False
        self.read.set_sensitive(False)
        self.fail("offline")
        return True

    def evaluate(self, script, callback):
        stamp = self.generation, self.web.get_uri()
        def result(value):
            self.busy = False
            if self.done:
                return
            if not self.ready or stamp != (self.generation, self.web.get_uri()):
                if self.ticket:
                    self.elsevier_result(None)
                return
            try:
                callback(value)
            except (TypeError, ValueError, KeyError, AttributeError):
                self.fail("incomplete")
        self.busy = True
        evaluate(self.web, script, result)

    def elsevier_result(self, value):
        self.app.elsevier(self.ticket, json.loads(value) if value else dict(kind="waiting"))

    def begin(self, *_):
        if self.ready and not self.reading:
            self.reading = True
            self.deadline = time.monotonic() + 100
            self.label.set_text("正在读取投稿…")
            self.poll()

    def poll(self):
        if self.done:
            return False
        if not self.reading:
            return True
        if time.monotonic() >= self.deadline:
            self.fail("manual" if self.attempted else "timeout")
        elif self.ready and not self.busy:
            url = self.web.get_uri()
            if not self.allow(url):
                self.fail("manual")
            elif self.interactive:
                if policy.readable(self.site, url, self.em):
                    self.evaluate(self.reader, self.accept)
            else:
                self.evaluate(self.probe, self.phase)
        return not self.done

    def phase(self, stage):
        if stage == "read" and policy.readable(self.site, self.web.get_uri(), self.em):
            self.evaluate(self.reader, self.accept)
        elif stage in ("denied", "verify", "manual", "limit"):
            self.fail(stage)
        elif stage in ("credentials", "identify"):
            self.login(stage == "identify")
        elif stage == "login" and self.site == "OpenReview" and not self.tried_home:
            self.tried_home = True
            self.navigate("https://openreview.net/login")
        elif not self.retry and (stage == "home" or
                self.site == "IEEE" and self.attempted and time.monotonic()-self.submitted > 15):
            self.retry = True
            self.navigate(self.start)

    def login(self, identify):
        if self.interactive or (identify and self.site not in ("Wiley", "Springer Nature")):
            return self.fail("manual")
        if self.attempted or identify and self.identified:
            if time.monotonic()-self.submitted > 15:
                self.fail("manual")
            return
        if self.pending.exists() or not policy.password_page(self.site, self.web.get_uri()):
            return self.fail("manual")
        try:
            row = self.app.vault.records().get(self.profile)
        except Exception:
            return self.fail("locked")
        if not row:
            return self.fail("manual")
        secret = dict(username=row["username"], password="" if identify else row["password"])
        fill = (self.owner.assets/"fill.js").read_text().replace("__PROVIDER__", self.site)
        self.submitted = time.monotonic()
        if identify:
            self.identified = True
        else:
            self.attempted = True
            self.pending.touch(mode=0o600)
        # The shared form validator checks the actual JS document again at execution.
        self.evaluate(fill.replace("__CREDENTIAL__",json.dumps(secret)),
                      lambda sent: self.fail("manual") if sent != "sent" else None)

    def accept(self, value):
        if not value:
            return
        data = json.loads(value)
        if data.get("limited"):
            return self.fail("limit", data.get("retry"))
        if "error" in data:
            return self.fail("incomplete")
        if self.batch:
            target = self.batch.accept(data)
            if target:
                self.deadline = time.monotonic()+85
                return self.navigate(target)
            data = dict(rows=self.batch.rows)
        rows = data["rows"]
        if not isinstance(rows,list) or len(rows)>5000 or any(r.get("source")!=self.site for r in rows):
            return self.fail("incomplete")
        self.pending.unlink(missing_ok=True)
        payload = json.dumps(data, ensure_ascii=False)
        if self.interactive:
            self.app.signal("receivePapers", payload, self.profile)
        else:
            self.app.event(kind="result", name=self.profile, reason="ok", data=payload, login=self.attempted)
        self.close()

    def fail(self, reason, seconds=None):
        if self.done:
            return
        if self.ticket:
            self.app.elsevier(self.ticket, dict(kind="limit" if reason=="limit" else "error",seconds=seconds))
            self.close()
        elif self.interactive:
            self.reading = False
            self.batch = policy.Batch() if self.site=="CMT" else None
            message={"offline":"官网加载失败，请检查网络后点「返回列表」重试",
                     "limit":"官网暂时限制访问，请稍后再试"}
            self.label.set_text(message.get(reason,"请检查登录状态，待完整列表加载后再读取"))
        elif reason=="verify":
            self.reading = False
            self.show()
            self.label.set_text("请在官网完成验证，返回作者列表后点击「读取投稿」")
        else:
            wait = int(seconds) if str(seconds).isdigit() and len(str(seconds))<9 else 300
            self.app.event(kind="result",name=self.profile,reason=reason,retry=max(wait*1000,30000))
            self.close()

    def cancel(self, *_):
        if self.ticket:
            self.app.elsevier(self.ticket, dict(kind="cancel"))
        elif self.mode=="sync":
            self.app.event(kind="result",name=self.profile,reason="verify")
        self.close()
        return True

    def close(self):
        if self.done:
            return
        self.done = True
        self.web.stop_loading()
        self.win.destroy()
        if self.ticket:
            self.owner.els = None
        else:
            self.owner.active = None
            if self.mode=="open" and policy.account(self.profile):
                self.app.event(kind="portal",name=self.profile,status="closed")
            after(10,self.owner.pump)
