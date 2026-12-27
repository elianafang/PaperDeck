"""Restore the pinned Apple Silicon cross-compilers into an isolated build directory."""
from pathlib import Path
from hashlib import sha256
import subprocess,sys
packages = {
'annotation':('annotation.jar','97dc45afefe3a1e421da42b8b6e9f90491477c45fc6178203e3a5e8a05ee8553','https://dl.google.com/dl/android/maven2/androidx/annotation/annotation/1.3.0/annotation-1.3.0.jar'),
'webkit':('webkit.zip','18a0a51ad129e0c8563f031d46c8a7e61169f56ae84e562a0d75686941262111','https://dl.google.com/dl/android/maven2/androidx/webkit/webkit/1.12.1/webkit-1.12.1.aar'),
'refs':('net48.zip','8a7e348538e7eb91351696911689f49e3d4f63f8bab517432bbe159b8b1104a2','https://api.nuget.org/v3-flatcontainer/microsoft.netframework.referenceassemblies.net48/1.0.3/microsoft.netframework.referenceassemblies.net48.1.0.3.nupkg'),
'wv':('webview.zip','5ea526bbd728adda0da4d31219267e96460494a427e4894c4e09d9f320f4b9aa','https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.3537.50/microsoft.web.webview2.1.0.3537.50.nupkg'),
'dotnet':('sdk.tgz','4ce04ab524f2e176506a7dbaf72020f5198af032a8cf685573de3fa9c2bf236b','https://builds.dotnet.microsoft.com/dotnet/Sdk/8.0.428/dotnet-sdk-8.0.428-osx-arm64.tar.gz'),
'jdk':('jdk.tgz','f2bd5afaaaa4c23eb4bf2c78913c7eb7d3d228e44209ffec652fb72388a2f25c','https://cdn.azul.com/zulu/bin/zulu17.66.19-ca-jdk17.0.19-macosx_aarch64.tar.gz'),
'android':('tools.zip','04e7f3a72044de4926fa038fa0e251a37bba1e1c3fb8beab6f8401bfd9eb4bf3','https://dl.google.com/android/repository/build-tools_r36_macosx.zip'),
'platform':('platform.zip','37607369a28c5b640b3a7998868d45898ebcb777565a0e85f9acf36f29631d2e','https://dl.google.com/android/repository/platform-36_r02.zip')
}
stage=Path(sys.argv[1]).resolve()
(stage/'archives').mkdir(exist_ok=True,parents=True)
for component,(name,digest,url) in packages.items():
    archive=stage/'archives'/name
    if not archive.exists():
        tmp=archive.with_suffix('.incomplete')
        subprocess.run(['curl','-fL','--retry','3','-o',tmp,url],check=True)
        tmp.rename(archive)
    h=sha256()
    with archive.open('rb') as f:
        for block in iter(lambda:f.read(1048576),b''):h.update(block)
    if h.hexdigest()!=digest:raise ValueError('Invalid archive '+name)
    print('Verified',name,flush=True)
    if '--verify-only' in sys.argv:continue
    out=stage/'tools'/component
    out.mkdir(exist_ok=True,parents=True)
    if name.endswith('.jar'):
        import shutil
        shutil.copyfile(archive,out/name)
    elif name.endswith('.zip'):
        subprocess.run(['unzip','-oq',archive,'-d',out],check=True)
    else:
        subprocess.run(['tar','xzf',archive,'-C',out]+(['--strip-components=1'] if component=='jdk' else []),check=True)
