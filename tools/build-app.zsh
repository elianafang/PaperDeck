#!/bin/zsh
set -euo pipefail
out=${1:A}
cd "${0:A:h:h}/source"
app="$out/PaperDeck.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
version=$(head -1 VERSION)
build=$(tail -1 VERSION)
mkdir -p "$bin" "$res"
for arch in arm64 x86_64; do
    flags=(-target "$arch-apple-macosx15.0" -O -whole-module-optimization -module-cache-path "$out/modules")
    if [[ ${PAPERDECK_INBOX:-0} == 1 ]]; then flags+=(-D PAPERDECK_INBOX); fi
    xcrun swiftc "${flags[@]}" main.swift PortableExport.swift Correspondence.swift Feedback.swift Editing.swift PasswordProtection.swift Preferences.swift PaperRefresh.swift PaperTable.swift SubmissionIndex.swift ConferenceSchedule.swift IEEEStore.swift PortalLogin.swift MacAutoLogin.swift ElsevierStore.swift SubmissionRefresh.swift Distribution.swift Updater.swift -o "$out/app-$arch"
done
lipo -create "$out"/app-{arm64,x86_64} -output "$bin/PaperDeck"
cp OpenReviewPortal.js IEEEPortal.js SpringerPortal.js ElsevierPortal.js "$res/"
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
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp ../brand/PaperDeck.icns "$res/"
for file in "$app"; do
    codesign --force --options runtime --sign "${PAPERDECK_IDENTITY:--}" "$file"
done
codesign --verify --deep --strict "$app"
lipo -archs "$bin/PaperDeck"
