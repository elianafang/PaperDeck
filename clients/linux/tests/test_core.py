"""Offline checks. Pass a staged app as PYTHONPATH or run beside the sources."""
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0,os.environ.get("PD_APP",str(Path(__file__).resolve().parents[1])))
import policy
from vault import Vault


class TestPolicy(unittest.TestCase):
    def test_origins(self):
        self.assertEqual(len(policy.HOME),10)
        self.assertEqual(len(policy.PASSWORDS),7)
        for name,url in policy.HOME.items():
            self.assertTrue(policy.allowed(name,url))
            self.assertFalse(policy.allowed(name,url.replace("https:","http:")))
            self.assertFalse(policy.allowed(name,url.replace("https://","https://n@")))
            self.assertFalse(policy.allowed(name,url.replace(policy.HOSTS[name],policy.HOSTS[name]+".invalid")))
            self.assertFalse(policy.password_page(name,"https://orcid.org/signin"))
            self.assertFalse(policy.readable(name,"https://orcid.org/signin"))
            self.assertFalse(policy.allowed(name,"https://orcid.org/signin"))
            self.assertFalse(policy.account(name+"~../"))
        self.assertTrue(policy.allowed("BMJ","https://orcid.org/signin",True))
        self.assertTrue(policy.password_page("IEEE","https://services10.ieee.org/idp/SSO.saml2"))
        self.assertFalse(policy.password_page("IEEE","https://services10.ieee.org:8443/idp/SSO.saml2"))
        self.assertFalse(policy.password_page("Wiley","https://authors.wiley.com/login"))
        self.assertFalse(policy.account("BMJ"))
        self.assertFalse(policy.account("ScholarOne"))
        self.assertEqual(policy.destination("scholarone/bmjopen"), ("ScholarOne", "https://mc.manuscriptcentral.com/bmjopen"))
        for bad in ["", "..", "id?token=1", "//example.org", "ab/c", "a#b", "%2f", "a"*65]:
            with self.assertRaises(ValueError):
                policy.destination("scholarone/" + bad)
        self.assertFalse(policy.account("Elsevier"))
        self.assertTrue(policy.bmj("abc-2026-0123").endswith("/abc-2026-0123"))
        for invalid in ["../", "//invalid.test", "fake?x=3", "a-1#x"]:
            with self.assertRaises(ValueError):
                policy.bmj(invalid)
            with self.assertRaises(ValueError):
                policy.elsevier(invalid)

    def test_cmt(self):
        batch=policy.Batch()
        self.assertTrue(batch.accept({"sites":["A","a","B"]}).endswith("/A/"))
        self.assertTrue(batch.accept({"site":"A","rows":[1]}).endswith("/B/"))
        with self.assertRaises(ValueError):
            batch.accept({"site":"A","rows":[2]})
        self.assertIsNone(batch.accept({"site":"B","rows":[3]}))
        self.assertEqual(batch.rows,[1,3])
        with self.assertRaises(ValueError):
            policy.Batch().accept({"sites":["../../"]})


class TestVault(unittest.TestCase):
    def test_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            keys={}
            def store(k,v=None):
                if v is not None:
                    keys[k]=v
                return keys.get(k)
            path=Path(tmp)/"vault"
            key="IEEE"
            other=key+"~"+"a"*32
            t="b"*32
            v=Vault(path,store)
            v.authorize(key,t,"setup",next="synthetic-pin")
            self.assertEqual(v.edit(key,t,"primary@example.invalid","fixture-secret"),"saved")
            self.assertFalse(b"fixture-secret" in path.read_bytes())
            self.assertFalse(b"primary@example" in path.read_bytes())
            self.assertEqual(path.stat().st_mode & 0o777,0o600)
            with self.assertRaises(PermissionError):
                v.edit(key,t,forget=True)
            v=Vault(path,store)
            self.assertEqual(v.records()[key]["password"],"fixture-secret")
            with self.assertRaises(PermissionError):
                v.authorize(key,t,"unlock","invalid")
            v.authorize(other,t,"unlock","synthetic-pin")
            self.assertEqual(v.edit(other,t,"PRIMARY@example.invalid","different"),"duplicate")
            v.authorize(other,t,"unlock","synthetic-pin")
            v.edit(other,t,"secondary@example.invalid","other-secret")
            self.assertNotEqual(v.records()[key]["session"],v.records()[other]["session"])
            v.authorize(key,t,"change","synthetic-pin","replacement")
            profile=v.profile_dir(key)
            v=Vault(path,lambda *args:None)
            self.assertEqual(v.profile_dir(key),profile)
            self.assertNotEqual(v.profile_dir(other),profile)
            with self.assertRaises(PermissionError):
                v.records()
            with self.assertRaises(PermissionError):
                v.authorize(key,t,"unlock","synthetic-pin")
            self.assertEqual(v.authorize(key,t,"unlock","replacement")["password"],"fixture-secret")
            self.assertFalse(v.automatic)
            v.edit(key,t,forget=True)
            self.assertEqual(list(v.records()),[other])

if __name__=="__main__":
    unittest.main()
