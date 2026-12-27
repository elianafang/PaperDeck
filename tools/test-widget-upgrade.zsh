#!/bin/zsh
# Test the real installer and recovery code using signed, short-lived stand-ins.
# No LaunchServices registration, WidgetKit requests, real settings or account data.
set -euo pipefail
cd "${0:A:h:h}"
work=$(mktemp -d /private/tmp/pd-upgrade-test.XXXXXX)
pids=()
function cleanup_widget_upgrade {
    for pid in "${pids[@]}"; do
        if [[ "$(/bin/ps -ww -p "$pid" -o comm= 2>/dev/null)" == "$work"/* ]]; then
            kill -TERM "$pid" 2>/dev/null || true
        fi
    done
    rm -rf "$work"
}
trap cleanup_widget_upgrade EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
let changed = WidgetUpgrade.retireDisplaced()
guard changed == (CommandLine.arguments.last == "retire") else {
    print("FAIL expected", CommandLine.arguments.last ?? "", "retired", changed)
    exit(1)
}
SWIFT
xcrun swiftc -module-cache-path "$work/modules" source/WidgetUpgrade.swift "$work/main.swift" -o "$work/host"
cat > "$work/widget.c" <<'C'
#include <unistd.h>
int main(void) { sleep(90); return 0; }
C
xcrun clang "$work/widget.c" -o "$work/widget"
cp source/install.sh "$work/"
ext=Contents/PlugIns/PaperDeckWidget.appex
exe=$ext/Contents/MacOS/PaperDeckWidget
function make_widget_fixture {
    local dest="$1" version="$2"
    mkdir -p "$dest/Contents/MacOS" "$dest/$ext/Contents/MacOS"
    cp "$work/host" "$dest/Contents/MacOS/PaperDeck"
    cp "$work/widget" "$dest/$exe"
    for folder in "$dest" "$dest/$ext"; do
        local id=app.paperdeck.mac bin=PaperDeck type=APPL
        if [[ "$folder" == *.appex ]]; then id+=.widget; bin+=Widget; type='XPC!'; fi
        cat > "$folder/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleExecutable</key><string>$bin</string>
<key>CFBundlePackageType</key><string>$type</string>
</dict></plist>
PLIST
    done
    codesign --force --sign - "$dest/$ext" 2>/dev/null
    codesign --force --sign - "$dest" 2>/dev/null
}
function start_widget_fixture {
    "$1/$exe" &
    pids+=($!)
    sleep 0.2
    kill -0 "$pids[-1]"
}
base="$work/Mock User"
app="$base/Applications/PaperDeck.app"
other="$work/Other installation/PaperDeck.app"
make_widget_fixture "$app" 38
make_widget_fixture "$other" 38
make_widget_fixture "$work/PaperDeck.app" 39
start_widget_fixture "$app"
start_widget_fixture "$other"
# Unlink a same-name, same-identifier executable from another install.
unlink "$other/$exe"
"$app/Contents/MacOS/PaperDeck" keep
kill -0 "$pids[1]" "$pids[2]"
echo 'PASS intact installation and displaced copy at a different path left alone'
# A damaged delivery must not disturb either the working bundle or its extension.
mkdir "$work/invalid"
cp source/install.sh "$work/invalid/install.sh"
ditto "$work/PaperDeck.app" "$work/invalid/PaperDeck.app"
plutil -replace CFBundleVersion -string 40 "$work/invalid/PaperDeck.app/Contents/Info.plist"
if HOME="$base" zsh -f "$work/invalid/install.sh" --no-launch >/dev/null 2>&1; then
    echo 'FAIL accepted damaged delivery'; exit 1
fi
[[ $(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist") == 38 ]]
kill -0 "$pids[1]" "$pids[2]"
echo 'PASS failed install kept the previous app and running widget'
# Replace the bundle in the isolated home using the actual update entry point.
HOME="$base" zsh -f "$work/install.sh" --no-launch
[[ $(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist") == 39 ]]
kill -0 "$pids[1]"
start_widget_fixture "$app"
"$app/Contents/MacOS/PaperDeck" retire
if kill -0 "$pids[1]" 2>/dev/null; then echo 'FAIL old extension still running';exit 1;fi
kill -0 "$pids[2]" "$pids[3]"
echo 'PASS upgrade retired only this installation’s stale extension'
"$app/Contents/MacOS/PaperDeck" keep
kill -0 "$pids[2]" "$pids[3]"
echo 'PASS repeat launch left active extension untouched'
