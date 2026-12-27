#!/bin/zsh
# Run only in a logged-in test session. Uses a fresh random Keychain item, removed on exit.
set -euo pipefail
cd "${0:A:h:h}"
d=$(mktemp -d /private/tmp/paperdeck-login.XXXXXXXX)
function cleanup_login_fixture {
    if [[ -f "$d/automatic-login.v1" ]]; then "${owner:-$d/check}" "$d" --remove || return 1; fi
    rm -rf "$d"
}
trap cleanup_login_fixture EXIT
python3 - "$d" <<'STUB'
import sys,pathlib
s=pathlib.Path("source/PasswordProtection.swift").read_text()
s=s[:s.index("        let id = Bundle.main")]+ '        return URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture")\n'+s[s.index("    }\n    let file: URL"):]
(pathlib.Path(sys.argv[1])/"fixture.swift").write_text(s)
STUB
inputs=(source/{SubmissionRefresh,PortalLogin,MacAutoLogin}.swift "$d/fixture.swift" tools/verify-mac-login.swift)
if [[ ${1:-} == --upgrade ]]; then
    identity=${PAPERDECK_IDENTITY:?Set your local signing identity}
    zsh -f tools/build-device-key.zsh "$d" --fixture
    app="$d/PaperDeck.app"
    root="$app/Contents"
    mkdir -p "$root/MacOS"
    owner="$root/MacOS/Check"
    for generation in one two; do
        echo "enum TestBuild { static let id = \"$generation\" }" >"$d/Build.swift"
        swiftc -D PAPERDECK_DEVICE_SERVICE -module-cache-path "$d/modules" "${inputs[@]}" source/DeviceKey/{Interface,Client}.swift "$d"/{Peer,Build}.swift -o "$d/$generation"
        mv "$d/$generation" "$owner"
        cat >"$root/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.paperdeck.fixture</string>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$generation</string>
</dict></plist>
PLIST
        codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
        codesign --verify --deep --strict "$app"
        codesign -dv --verbose=4 "$app" 2>&1 | grep '^CDHash=' >"$d/$generation.hash"
        if [[ $generation == one ]]; then "$owner" "$d" --create;fi
    done
    if cmp -s "$d/one.hash" "$d/two.hash"; then exit 1;fi
    "$owner" "$d" --upgrade-read
    ditto "$app" "$d/Unrelated.app"
    codesign -f --sign - --identifier app.paperdeck.unrelated --options runtime "$d/Unrelated.app"
    "$d/Unrelated.app/Contents/MacOS/Check" "$d" --reject-unrelated
    "$owner" "$d" --repair-test
    "$owner" "$d" --browser
    "$owner" "$d" --remove
    exit 0
fi
swiftc -module-cache-path "$d/modules" "${inputs[@]}" -o "$d/check"
if [[ ${1:-} == --springer-session || ${1:-} == --publishers ]]; then
    "$d/check" "$d" "$1"
    exit 0
fi
"$d/check" "$d" --create
"$d/check" "$d" --browser
"$d/check" "$d" --restart
"$d/check" "$d" --remove
