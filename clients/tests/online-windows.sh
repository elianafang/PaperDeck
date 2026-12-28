#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$1
export DOTNET_ROOT="$stage/tools/dotnet" DOTNET_CLI_HOME="$stage/dhome" DOTNET_CLI_TELEMETRY_OPTOUT=1
run=$(mktemp -d "$stage/Windows-live.XXXX")
refs=()
for lib in "$DOTNET_ROOT"/packs/Microsoft.NETCore.App.Ref/*/ref/net8.0/*.dll;do refs+=("-r:$lib");done
unzip -oq "$stage/verified/releases_PaperDeck-1.2.26-r2-windows-x64.zip" -d "$run"
python3 - "$run" <<'PY'
import base64,sys,subprocess
from pathlib import Path
mod=subprocess.check_output(['openssl','rsa','-pubin','-in','tools/update-public.pem','-noout','-modulus']).decode().split('=')[1].strip()
for i in (26,27):
 (Path(sys.argv[1])/f'Key{i}.cs').write_text('static class Publisher { internal const int Build='+str(i)+'; internal const string Modulus="'+base64.b64encode(bytes.fromhex(mod)).decode()+'"; }')
PY
build_test(){
 local dir="$1" build="$2" main="$3"
 echo '{"runtimeOptions":{"tfm":"net8.0","framework":{"name":"Microsoft.NETCore.App","version":"8.0.0"}}}' >"$dir/Test.runtimeconfig.json"
 "$DOTNET_ROOT/dotnet" "$DOTNET_ROOT/sdk/8.0.428/Roslyn/bincore/csc.dll" -nologo -noconfig -nostdlib+ -nowarn:0162 -main:"$main" -out:"$dir/Test.dll" "${refs[@]}" "$run/Key$build.cs" windows/{Release,Updates,UpdateHelper}.cs tests/OnlineWindows.cs
}
# Run the updater using the prior public build 26.
build_test "$run" 26 PaperDeck
cp "$run/Test.dll" "$run/PaperDeck.Update.exe"
"$DOTNET_ROOT/dotnet" "$run/Test.dll"
stageDirs=("$run"/.paperdeck-*)
dir=${stageDirs[0]}
cmp "$dir/release.zip" dist/PaperDeck-1.2.26-r3-windows-x64.zip
cmp "$dir/release.txt" dist/windows.txt
build_test "$dir" 26 UpdateHelper
"$DOTNET_ROOT/dotnet" "$dir/Test.dll" 12345
python3 - "$run" <<'PY'
from pathlib import Path
import sys,zipfile
with zipfile.ZipFile('dist/PaperDeck-1.2.26-r3-windows-x64.zip') as z:
 for file in z.namelist():assert z.read(file)==(Path(sys.argv[1])/file).read_bytes(),file
 print('Verified all',len(z.namelist()),'installed files against release')
PY
build_test "$run" 27 PaperDeck
read -r flag token < <(cat "$run/restart-args";echo)
"$DOTNET_ROOT/dotnet" "$run/Test.dll" "$flag" "$token"
test ! -d "$dir"
echo 'Windows live update core passed'
