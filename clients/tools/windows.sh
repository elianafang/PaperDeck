#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=${1:?build directory}
export DOTNET_ROOT="$stage/tools/dotnet" DOTNET_CLI_HOME="$stage/dhome" DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
pkg="$stage/win"
wv="$stage/tools/wv"
ref="$stage/tools/refs/build/.NETFramework/v4.8"
python3 -B tools/prepare.py windows "$pkg/assets"
mkdir -p "$PWD/dist"
cp "$wv/lib/net462/"Microsoft.Web.WebView2.{Core,WinForms}.dll "$wv/runtimes/win-x64/native/WebView2Loader.dll" "$wv/"{NOTICE,LICENSE}.txt "$pkg/"
python3 - "$stage/Publisher.cs" <<'PY'
import base64,sys,subprocess
m=subprocess.check_output(['openssl','rsa','-pubin','-in','tools/update-public.pem','-noout','-modulus']).decode().strip().split('=')[1]
open(sys.argv[1],'w').write('static class Publisher { internal const int Build=29; internal const string Modulus="'+base64.b64encode(bytes.fromhex(m)).decode()+'"; }')
PY
compile_client() {
 "$DOTNET_ROOT/dotnet" "$DOTNET_ROOT/sdk/8.0.428/Roslyn/bincore/csc.dll" -nologo -noconfig -nostdlib+ -target:winexe -platform:x64 -optimize+ -utf8output -codepage:65001 -win32icon:"$pkg/logo.ico" -r:"$ref/"{mscorlib,System,System.Core,System.Windows.Forms,System.Drawing,System.Web.Extensions,System.Security,System.Net.Http,System.IO.Compression}.dll windows/Release.cs "$stage/Publisher.cs" "$@"
}
compile_client -out:"$pkg/PaperDeck.exe" -resource:"$pkg/assets/elsevier-step.js",elsevier-step.js -r:"$pkg/"Microsoft.Web.WebView2.{Core,WinForms}.dll windows/{PaperDeck,Elsevier,Automation,Updates,WidgetLayout,WidgetWindow}.cs
compile_client -out:"$pkg/PaperDeck.Update.exe" windows/UpdateHelper.cs
zipfile=${2:-"$PWD/dist/PaperDeck-1.2.27-r2-windows-x64.zip"}
(cd "$pkg";zip -q -X "$zipfile" PaperDeck.exe PaperDeck.Update.exe Microsoft.Web.WebView2.{Core,WinForms}.dll WebView2Loader.dll LICENSE.txt NOTICE.txt assets/{reader,probe,fill}.js assets/update-public.pem assets/ui/{index.html,automation.js,automation.css,model.js,deck.js,deck.css,icon.png,touch.png})
file "$pkg/PaperDeck.exe"
unzip -tq "$zipfile"
