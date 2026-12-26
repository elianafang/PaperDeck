#!/bin/zsh
# A signed XPC bundle is built once and reused verbatim. Never regenerate it
# for a routine release; a service update requires an explicit migration.
set -euo pipefail
cd "${0:A:h:h}"
out=${1:A}
id=${PAPERDECK_IDENTITY:?Set your local signing identity}
[[ $id =~ '^[0-9A-F]{40}$' ]] || exit 2
client=app.paperdeck.mac
cache="$HOME/Library/Application Support/PaperDeck Local Builds/$id/DeviceKey-v1"
flags=()
if [[ ${2:-} == --fixture ]]; then
    client=app.paperdeck.fixture
    cache="$out/fixture-cache"
    flags=(-D DEVICE_KEY_FIXTURE)
fi
service="$client.DeviceKey"
mkdir -p "$out" "$out/PaperDeck.app/Contents/XPCServices"
cat >"$out/Peer.swift" <<SWIFT
enum Peer {
    static let service = "$service"
    static let client = #"identifier "$client" and certificate leaf = H"$id""#
    static let server = #"identifier "$service" and certificate leaf = H"$id""#
}
SWIFT
fingerprint=$(cat source/DeviceKey/{Interface,main}.swift "$out/Peer.swift" | shasum -a 256 | cut -d' ' -f1)
pin="$cache.sha256"
if [[ ! -e "$cache" ]]; then
    if [[ $client == app.paperdeck.mac && -e "$pin" ]]; then
        echo 'Restore the pinned DeviceKey-v1 bundle from your backup before building.' >&2
        exit 1
    fi
    work=$(mktemp -d "$out/device.XXXXXXXX")
    stage="$work/cache/DeviceKey.xpc"
    mkdir -p "$stage/Contents/MacOS"
    for arch in arm64 x86_64; do
        xcrun swiftc -target "$arch-apple-macosx15.0" -O -whole-module-optimization -module-cache-path "$out/modules" "${flags[@]}" source/DeviceKey/{Interface,main}.swift "$out/Peer.swift" -o "$work/key-$arch"
    done
    lipo -create "$work"/key-{arm64,x86_64} -output "$stage/Contents/MacOS/DeviceKey"
    cat >"$stage/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$service</string>
<key>CFBundleExecutable</key><string>DeviceKey</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>XPCService</key><dict><key>ServiceType</key><string>Application</string><key>JoinExistingSession</key><true/></dict>
</dict></plist>
PLIST
    codesign --force --timestamp=none --options runtime --sign "$id" "$stage"
    echo "$fingerprint" >"$work/cache/source.sha256"
    mkdir -p "${cache:h}"
    mv "$work/cache" "$cache"
    shasum -a 256 "$cache/DeviceKey.xpc/Contents/MacOS/DeviceKey" | cut -d' ' -f1 > "$pin"
fi
[[ "$(<"$cache/source.sha256")" == "$fingerprint" ]] || { echo 'DeviceKey source changed. Plan migration before changing the helper.' >&2; exit 1; }
codesign -v --strict --all-architectures -R="identifier \"$service\" and certificate leaf = H\"$id\"" "$cache/DeviceKey.xpc"
if [[ $client == app.paperdeck.mac ]]; then
    [[ $(shasum -a 256 "$cache/DeviceKey.xpc/Contents/MacOS/DeviceKey" | cut -d' ' -f1) == "$(<"$pin")" ]] || exit 1
fi
ditto "$cache/DeviceKey.xpc" "$out/PaperDeck.app/Contents/XPCServices/DeviceKey.xpc"
