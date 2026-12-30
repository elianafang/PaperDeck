"""An encrypted local account file with an optional Secret Service recovery key."""
import base64
import json
import os
import re
import secrets
import tempfile
import time
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.scrypt import Scrypt

from policy import account


def write(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as tmp:
        try:
            json.dump(data, tmp)
            tmp.flush()
            os.fsync(tmp.fileno())
            os.replace(tmp.name, path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)


def encode(data):
    return base64.b64encode(data).decode("ascii")


def derive(pin, salt):
    return Scrypt(base64.b64decode(salt), length=32, n=32768, r=8, p=2).derive(pin.encode())


def seal(key, value, scope):
    nonce = secrets.token_bytes(12)
    return encode(nonce + AESGCM(key).encrypt(nonce, value, scope.encode()))


def unseal(key, value, scope):
    raw = base64.b64decode(value)
    return AESGCM(key).decrypt(raw[:12], raw[12:], scope.encode())


def keyring(identifier, create=None):
    # Never unlock or create a keyring during refresh. Machines without Secret
    # Service can still use the encrypted file by unlocking the editor once.
    import secretstorage
    from contextlib import closing
    with closing(secretstorage.dbus_init()) as bus:
        collection = secretstorage.Collection(bus, "/org/freedesktop/secrets/aliases/default")
        if collection.is_locked():
            return None
        attr = {"application": "app.paperdeck.Linux", "vault": identifier}
        if create is not None:
            collection.create_item("PaperDeck · 自动登录", attr, create, replace=True,
                                   content_type="application/octet-stream")
            return create
        for item in collection.search_items(attr):
            if not item.is_locked():
                return item.get_secret()


class Vault:
    def __init__(self, path, store=keyring):
        self.path = path
        self.store = store
        self.data = json.loads(path.read_text()) if path.exists() else {}
        self.grant = None
        self.session = None
        self.failures = 0
        self.next_try = 0
        self.automatic = False

    def read(self, key):
        if not self.data:
            return {}
        return json.loads(unseal(key, self.data["records"], self.data["id"]))

    def profile_dir(self, name):
        # Reopen existing cookies even if Secret Service is locked. Only a
        # random directory suffix is public, never the browser session itself.
        if name not in self.data.get("accounts", []):
            return name
        suffix = self.data.get("profiles", {}).get(name) or self.records()[name]["session"]
        if not account(name) or not re.fullmatch("[a-f0-9]{32}", suffix):
            raise ValueError()
        return name + "-" + suffix

    def records(self):
        if not self.data:
            return {}
        key = self.session
        if not key:
            key = self.store(self.data["id"])
            if not key:
                raise PermissionError()
        rows = self.read(key)
        self.automatic = self.session is None
        return rows

    def authorize(self, name, ticket, mode, pin="", next=""):
        self.grant = None
        if not account(name) or not re.fullmatch(r"[0-9a-f]{32}", ticket):
            raise ValueError()
        if time.monotonic() < self.next_try:
            raise BlockingIOError()
        setup = mode == "setup"
        if mode not in ("setup", "change", "unlock") or setup == bool(self.data) or len(pin)>128:
            raise PermissionError()
        doc = dict(self.data)
        if setup:
            doc["id"] = secrets.token_hex(16)
            key = secrets.token_bytes(32)
            doc["records"] = seal(key, b"{}", doc["id"])
        else:
            try:
                key = unseal(derive(pin, doc["salt"]), doc["wrapped"], doc["id"] + "/unlock")
            except Exception:
                self.failures += 1
                if self.failures >= 5:
                    self.next_try = time.monotonic() + min(120, 5 * self.failures)
                raise PermissionError() from None
        rows = self.read(key)
        self.failures = self.next_try = 0
        if setup or mode == "change":
            if not 4 <= len(next.strip()) <= 128:
                raise ValueError()
            doc["salt"] = encode(secrets.token_bytes(16))
            doc["wrapped"] = seal(derive(next, doc["salt"]), key, doc["id"] + "/unlock")
            write(self.path, doc)
            self.data = doc
        try:
            self.automatic = self.store(doc["id"], key) == key
        except Exception:
            self.automatic = False
        self.session = None if self.automatic else key
        if mode == "change":
            return {"kind": "pinChanged"}
        self.grant = (name, ticket, time.monotonic() + 300, key)
        row = rows.get(name, {})
        return dict(kind="editor", username=row.get("username", ""), password=row.get("password", ""))

    def edit(self, name, ticket, username=None, password=None, forget=False):
        grant, self.grant = self.grant, None
        if not grant or grant[:2] != (name, ticket) or time.monotonic() >= grant[2]:
            raise PermissionError()
        rows = self.read(grant[3])
        if forget:
            rows.pop(name, None)
        else:
            login = username.strip()
            if not login or len(login)>512 or not password or len(password)>1024:
                raise ValueError()
            if any(k != name and k.split("~")[0] == name.split("~")[0] and
                   v["username"].casefold() == login.casefold() for k, v in rows.items()):
                return "duplicate"
            old = rows.get(name, {})
            if old and old["username"] != login:
                raise ValueError()
            rows[name] = dict(username=login, password=password, session=old.get("session") or secrets.token_hex(16))
        doc = dict(self.data, accounts=list(rows), profiles={k:v["session"] for k,v in rows.items()},
                   records=seal(grant[3], json.dumps(rows).encode(), self.data["id"]))
        write(self.path, doc)
        self.data = doc
        return "forgotten" if forget else "saved"
