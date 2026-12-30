"""Run only in a disposable test desktop with a private keyring and DBus session."""
import os
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

assert os.environ.get("PD_ISOLATED")=="1"
sys.path.insert(0,os.environ["PD_APP"])
from vault import Vault

with TemporaryDirectory() as t:
    path=Path(t)/"vault"
    v=Vault(path)
    ticket="c"*32
    v.authorize("IEEE",ticket,"setup",next="temporary-pass")
    assert v.automatic, "no keyring in test session"
    v.edit("IEEE",ticket,"primary@example.invalid","synthetic-secret")
    assert Vault(path).records()["IEEE"]["password"]=="synthetic-secret"
    import secretstorage
    bus=secretstorage.dbus_init()
    for item in secretstorage.Collection(bus,"/org/freedesktop/secrets/aliases/default").search_items(
            {"application":"app.paperdeck.Linux","vault":v.data["id"]}):
        item.delete()
    bus.close()
    print("PASS isolated Secret Service and encrypted vault reopen")
