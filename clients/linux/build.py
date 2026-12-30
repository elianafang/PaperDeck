"""Assemble architecture-independent .deb and unpack-and-run archives, on Linux or macOS."""
import gzip
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
VERSION, BUILD=(ROOT/"source/VERSION").read_text().split()
EPOCH=int(os.environ.get("SOURCE_DATE_EPOCH","1704067200"))
NAME="paperdeck_"+VERSION+"~linux"+BUILD+"_all"
CONTROL=f"""Package: paperdeck
Version: {VERSION}~linux{BUILD}
Section: utils
Priority: optional
Architecture: all
Maintainer: PaperDeck <noreply@pilab.work>
Homepage: https://paperdeck.pilab.work/
Depends: python3 (>= 3.10), python3-gi, gir1.2-gtk-3.0, gir1.2-webkit2-4.1, python3-cryptography, python3-secretstorage, fonts-noto-cjk | fonts-wqy-zenhei | fonts-arphic-uming
Recommends: gir1.2-ayatanaappindicator3-0.1, default-dbus-session-bus | dbus-session-bus, gnome-keyring | kwalletmanager
Description: PaperDeck submission dashboard and desktop widgets
 Track conference and journal submissions using official author sites.
"""
ENTRY="""[Desktop Entry]
Type=Application
Name=PaperDeck
GenericName=Submission tracker
GenericName[zh_CN]=论文投稿看板
Exec=paperdeck
Icon=paperdeck
Categories=Office;Education;
Keywords=journal;conference;submission;paper;
StartupNotify=true
StartupWMClass=Paperdeck
Terminal=false
"""

def archive(path):
    buf=io.BytesIO()
    with tarfile.open(mode="w",fileobj=buf,format=tarfile.GNU_FORMAT) as tar:
        for f in sorted(path.rglob("*")):
            if f.is_symlink():
                raise ValueError(f)
            entry=tar.gettarinfo(str(f),"./"+str(f.relative_to(path)))
            entry.uid=entry.gid=0
            entry.uname=entry.gname="root"
            entry.mtime=EPOCH
            entry.mode=0o755 if f.is_dir() or f.name=="paperdeck" else 0o644
            if f.is_file():
                tar.addfile(entry,io.BytesIO(f.read_bytes()))
            else:
                tar.addfile(entry)
    return gzip.compress(buf.getvalue(),compresslevel=9,mtime=EPOCH)


def deb(file,control,data):
    with file.open("wb") as stream:
        stream.write(b"!<arch>\n")
        for title,body in (("debian-binary",b"2.0\n"),("control.tar.gz",archive(control)),("data.tar.gz",archive(data))):
            stream.write(f"{title:<16}{EPOCH:<12}{0:<6}{0:<6}{'100644':<8}{len(body):<10}\x60\n".encode())
            stream.write(body)
            if len(body)%2:
                stream.write(b"\n")


def build(out):
    out.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)
        ctl,tree=root/"control",root/"package"
        app=tree/"usr/share/paperdeck"
        ctl.mkdir()
        (ctl/"control").write_text(CONTROL)
        for d in (app,tree/"usr/bin",tree/"usr/share/applications",tree/"usr/share/pixmaps",tree/"usr/share/doc/paperdeck"):
            d.mkdir(parents=True,exist_ok=True)
        env=dict(os.environ,PD_VERSION=VERSION)
        subprocess.run([sys.executable,"-B",str(HERE.parent/"tools/prepare.py"),"linux",str(app/"assets")],env=env,check=True)
        for file in ["browser.py","desktop.py","main.py","policy.py","vault.py"]:
            compile((HERE/file).read_text(),file,"exec")
            shutil.copyfile(HERE/file,app/file)
        shutil.copyfile(app/"assets/ui/icon.png",tree/"usr/share/pixmaps/paperdeck.png")
        shutil.copyfile(HERE/"LICENSE",tree/"usr/share/doc/paperdeck/copyright")
        shutil.copyfile(HERE/"README.md",tree/"usr/share/doc/paperdeck/README.md")
        (tree/"usr/share/applications/app.paperdeck.Linux.desktop").write_text(ENTRY)
        (tree/"usr/bin/paperdeck").write_text('#!/bin/sh\nexec /usr/bin/python3 -EsB /usr/share/paperdeck/main.py "$@"\n')
        deb(out/(NAME+".deb"),ctl,tree)
        shutil.copyfile(HERE/"README.md",app/"README.md")
        shutil.copyfile(HERE/"LICENSE",app/"LICENSE")
        (app/"paperdeck").write_text('#!/bin/sh\ncd "$(dirname "$0")" || exit 1\nexec /usr/bin/python3 -EsB ./main.py "$@"\n')
        (out/(NAME+".tar.gz")).write_bytes(archive(app.parent/"paperdeck"))
        print(out/(NAME+".deb"))


if __name__=="__main__":
    build(Path(sys.argv[1]).resolve())
