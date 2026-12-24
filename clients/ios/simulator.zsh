#!/bin/zsh
# Build, verify and launch on a dedicated iPhone. Does not enter credentials or accept agreements.
set -euo pipefail
cd "${0:A:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [[ ! -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]]; then
  echo 'Waiting for the complete Xcode install.' >&2
  exit 10
fi
xcodebuild -checkFirstLaunchStatus || { echo 'Finish Xcode first launch in the app.' >&2;exit 11; }
python3 -B prepare.py
stage=${1:-${TMPDIR:-/tmp}/PaperDeck-iOS-Derived}
mkdir -p "$stage"
xcrun simctl list -j > "$stage/inventory.json"
device=$(python3 - "$stage/inventory.json" <<'PY'
import json,sys,subprocess
inv=json.load(open(sys.argv[1]))
runtimes=sorted([r for r in inv['runtimes'] if r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-') and r.get('isAvailable') and int(r['version'].split('.')[0])>=17],key=lambda r:tuple(map(int,r['version'].split('.'))),reverse=True)
if not runtimes:
 print('Require iOS Simulator 17+. Run xcodebuild -downloadPlatform iOS after first launch.',file=sys.stderr)
 sys.exit(12)
runtime=runtimes[0]['identifier']
existing=next((d['udid'] for d in inv['devices'].get(runtime,[]) if d.get('name')=='PaperDeck Test' and d['isAvailable']),None)
if existing:print(existing)
else:
 for model in ('iPhone 16','iPhone 15','iPhone 17','iPhone 15 Pro','iPhone 14'):
  kind=next((d['identifier'] for d in inv['devicetypes'] if d['name']==model),None)
  if kind:
   r=subprocess.run(['xcrun','simctl','create','PaperDeck Test',kind,runtime],capture_output=True,text=True)
   if not r.returncode:
    print(r.stdout.strip())
    break
 else:sys.exit('No compatible iPhone device type')
PY
)
[[ -n "$device" ]]
xcodebuild -project PaperDeck.xcodeproj -scheme PaperDeck -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$stage" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build
app="$stage/Build/Products/Debug-iphonesimulator/PaperDeck.app"
[[ -f "$app/DeckAssets/ui/mobile.js" && -f "$app/PlugIns/PaperDeckSafari.appex/manifest.json" && -d "$app/PlugIns/PaperDeckWidget.appex" ]]
xcrun simctl bootstatus "$device" -b
if [[ -d "$DEVELOPER_DIR/Applications/Simulator.app" ]]; then
  open -a "$DEVELOPER_DIR/Applications/Simulator.app" --args -CurrentDeviceUDID "$device"
elif [[ -d "$DEVELOPER_DIR/../Applications/DeviceHub.app" ]]; then
  open -a "$DEVELOPER_DIR/../Applications/DeviceHub.app"
fi
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" app.paperdeck.mobile
echo "Launched on PaperDeck Test ($device). Verify the UI before requesting an account."
