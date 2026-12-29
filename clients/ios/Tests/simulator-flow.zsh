#!/bin/zsh
# Run against synthetic HTML only. Never install the fixture in the shipping bundle.
set -euo pipefail
cd "${0:A:h:h}"
device=${1:?Specify the booted PaperDeck Test simulator UDID, or build}
stage=${2:?Specify a disposable build directory}
app="$stage/Fixture.app"
bundle=app.paperdeck.test.fixture
mkdir -p "$app"
cp -R DeckAssets "$app/"
mkdir -p "$app/FixtureSafari"
cp Safari/Resources/{portal,capture,background}.js "$app/FixtureSafari/"
python3 - "$app/Info.plist" "$bundle" "$stage/fixture.entitlements" <<'PY'
import sys,plistlib
group='group.app.paperdeck.test.fixture'
with open(sys.argv[3],'wb') as f:plistlib.dump({'com.apple.security.application-groups':[group]},f)
info=dict(CFBundleDevelopmentRegion='en',PaperDeckGroup=group,CFBundleDisplayName='PaperDeck Test',CFBundleName='Fixture',CFBundleExecutable='Fixture',
          CFBundleIdentifier=sys.argv[2], CFBundlePackageType='APPL',CFBundleVersion='1',
          CFBundleShortVersionString='1.0',MinimumOSVersion='17.0',UIDeviceFamily=[1,2],
          UILaunchScreen={},UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False,UISceneConfigurations={}))
with open(sys.argv[1],'wb') as f:plistlib.dump(info,f)
PY
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$(uname -m)-apple-ios17.0-simulator" -parse-as-library -D PAPERDECK_TEST_FIXTURE -module-name Fixture \
    -module-cache-path "$stage/cache" Tests/{SimulatorFlow,ElsevierFixture,WebKitFlow,WidgetLinks,AccountFlow,WidgetLayout}.swift Widget/Overview.swift \
    Safari/SafariWebExtensionHandler.swift PaperDeck.swift ElsevierSession.swift Accounts.swift Automation.swift Vault.swift Shared/Shared.swift -o "$app/Fixture"
codesign --force -s - --entitlements "$stage/fixture.entitlements" "$app"
if [[ "$device" = build ]];then exit 0;fi
xcrun simctl list -j devices | python3 -c 'import json,sys; assert any(d["name"]=="PaperDeck Test" and d["state"]=="Booted" and d["udid"]==sys.argv[1] for devices in json.load(sys.stdin)["devices"].values() for d in devices)' "$device"
xcrun simctl install "$device" "$app"
trap 'xcrun simctl uninstall "$device" "$bundle"' EXIT
xcrun simctl launch --console "$device" "$bundle" --account-seed | tee "$stage/seed.log"
grep -q 'PASS synthetic account seed' "$stage/seed.log"
xcrun simctl launch --console "$device" "$bundle" --account-restart | tee "$stage/restart.log"
grep -q 'PASS synthetic account restart' "$stage/restart.log"
xcrun simctl launch --console "$device" "$bundle" | tee "$stage/fixture.log"
grep -q 'PASS iOS WebKit suite' "$stage/fixture.log"
