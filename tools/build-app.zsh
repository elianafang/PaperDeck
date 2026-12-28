#!/bin/zsh
set -euo pipefail
out=${1:A}
cd "${0:A:h:h}/source"
deviceArgs=()
if [[ -n ${PAPERDECK_IDENTITY:-} && $PAPERDECK_IDENTITY != - ]]; then
    [[ $PAPERDECK_IDENTITY =~ '^[0-9A-F]{40}$' ]] || {
        echo 'Set PAPERDECK_IDENTITY to the uppercase fingerprint of your signing identity.' >&2
        exit 1
    }
    zsh -f ../tools/build-device-key.zsh "$out"
    deviceArgs=(-D PAPERDECK_DEVICE_SERVICE DeviceKey/Interface.swift DeviceKey/Client.swift "$out/Peer.swift")
fi
app="$out/PaperDeck.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
version=$(head -1 VERSION)
build=$(tail -1 VERSION)
widget="$app/Contents/PlugIns/PaperDeckWidget.appex"
mkdir -p "$bin" "$res" "$widget/Contents/MacOS" "$widget/Contents/Resources"
for arch in arm64 x86_64; do
    flags=(-target "$arch-apple-macosx15.0" -O -whole-module-optimization -module-cache-path "$out/modules")
    if [[ ${PAPERDECK_INBOX:-0} == 1 ]]; then flags+=(-D PAPERDECK_INBOX); fi
    # Start through AppKit's extension entry point so WidgetKit gets a host context.
    xcrun swiftc "${flags[@]}" -application-extension -Xlinker -e -Xlinker _NSExtensionMain -parse-as-library WidgetSnapshot.swift WidgetPaperViews.swift Widget/PaperDeckWidget.swift -o "$out/widget-$arch"
    xcrun swiftc "${flags[@]}" "${deviceArgs[@]}" main.swift AccountDeck.swift WidgetUpgrade.swift WidgetSnapshot.swift WidgetPaperViews.swift WidgetDetails.swift WidgetSelection.swift PortableExport.swift Correspondence.swift Feedback.swift Editing.swift PasswordProtection.swift Preferences.swift PaperRefresh.swift CMTConsole.swift PaperTable.swift SubmissionRemoval.swift SubmissionIndex.swift ConferenceSchedule.swift IEEEStore.swift PortalLogin.swift MacAutoLogin.swift ElsevierLinks.swift ElsevierQuery.swift ElsevierStore.swift SubmissionRefresh.swift Distribution.swift Updater.swift ChangeLog.swift -o "$out/app-$arch"
done
lipo -create "$out"/app-{arm64,x86_64} -output "$bin/PaperDeck"
lipo -create "$out"/widget-{arm64,x86_64} -output "$widget/Contents/MacOS/PaperDeckWidget"
cp ../clients/shared/icon.png "$widget/Contents/Resources/"
cat > "$widget/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.paperdeck.mac.widget</string>
<key>CFBundleDisplayName</key><string>PaperDeck</string>
<key>CFBundleName</key><string>PaperDeckWidget</string>
<key>CFBundleExecutable</key><string>PaperDeckWidget</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
</dict>
</dict></plist>
PLIST
codesign --force --timestamp=none --options runtime --entitlements Widget/Widget.entitlements --sign "${PAPERDECK_IDENTITY:--}" "$widget"
cp release-notes.json CMTPortal.js OpenReviewPortal.js IEEEPublishing.js SpringerPortal.js PublisherPortal.js ElsevierPortal.js "$res/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.paperdeck.mac</string>
<key>CFBundleName</key><string>PaperDeck</string>
<key>CFBundleIconFile</key><string>PaperDeck.icns</string>
<key>CFBundleExecutable</key><string>PaperDeck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>app.paperdeck.mac.settings</string>
<key>CFBundleURLSchemes</key><array><string>paperdeck</string></array>
</dict></array>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp ../brand/PaperDeck.icns "$res/"
for file in "$app"; do
    codesign --force --timestamp=none --options runtime --sign "${PAPERDECK_IDENTITY:--}" "$file"
done
codesign --verify --deep --strict "$app"
lipo -archs "$bin/PaperDeck"
