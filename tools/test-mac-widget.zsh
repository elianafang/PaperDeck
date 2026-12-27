#!/bin/zsh
# Test the extension's data contract with synthetic counts in a temporary folder.
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/pd-widget.XXXXXX")
trap 'rm -rf "$stage"' EXIT
cat > "$stage/main.swift" <<'SWIFT'
import Foundation
let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("summary.json")
let summary = WidgetSnapshot(pending: 9, accepted: 3, conferences: 7, journals: 5,
                             lastUpdate: Date(timeIntervalSince1970: 10000), needsAttention: false)
func check(_ ok: Bool) { precondition(ok) }
let overview = WidgetSnapshot.overviewKind, detail = WidgetSnapshot.detailKind
check(overview != detail)
check(WidgetSnapshot.Placement(kinds:[]) == .noneInstalled)
check(WidgetSnapshot.Placement(kinds:[overview]) == .overview)
check(WidgetSnapshot.Placement(kinds:[detail]) == .details)
check(WidgetSnapshot.Placement(kinds:[overview,detail]) == .details)
check(try !WidgetSnapshot.publish(nil, at:file))
check(try WidgetSnapshot.publish(summary, at:file))
check(try !WidgetSnapshot.publish(summary, at:file))
check(WidgetSnapshot.load(from:file) == summary && summary.total == 12)
let data = try Data(contentsOf:file)
let object = try JSONSerialization.jsonObject(with:data) as! [String:Any]
check(Set(object.keys) == ["pending","accepted","conferences","journals","lastUpdate","needsAttention"])
var withTitles = summary
withTitles.preview = .init(rows: [.init(title: "Preview paper", venue: "Demo", number: "#1",
    status: "在投", accepted: false, conference: true, rating: "3/5", assessment: nil)])
check(try WidgetSnapshot.publish(withTitles, at:file))
check(WidgetSnapshot.load(from:file) == withTitles)
check(withTitles.detailCount == 12)
withTitles.preview?.listCount = 39
check(try WidgetSnapshot.publish(withTitles, at:file))
withTitles.preview?.listCount = 40
check(try WidgetSnapshot.publish(withTitles, at:file))
check(WidgetSnapshot.load(from:file)?.detailCount == 40)
check(try !WidgetSnapshot.publish(withTitles, at:file))
check(try WidgetSnapshot.publish(summary, at:file))
check(try !String(contentsOf:file, encoding:.utf8).contains("Preview paper"))
try Data("{}".utf8).write(to:file)
check(WidgetSnapshot.load(from:file) == nil)
check(try WidgetSnapshot.publish(summary, at:file))
check(try WidgetSnapshot.publish(nil, at:file))
check(!FileManager.default.fileExists(atPath:file.path))
print("PASS gallery selection, aggregate-only snapshot, deduplication, recovery and removal")
SWIFT
xcrun swiftc -module-cache-path "$stage/modules" "$stage/main.swift" source/WidgetSnapshot.swift -o "$stage/test"
"$stage/test" "$stage"
if [[ -n ${1:-} ]]; then
    app="${1:A}"
    extension="$app/Contents/PlugIns/PaperDeckWidget.appex"
    codesign --verify --deep --strict "$app"
    codesign --verify --strict "$extension"
    plist="$extension/Contents/Info.plist"
    [[ $(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$plist") == com.apple.widgetkit-extension ]]
    for key in CFBundleVersion CFBundleShortVersionString; do
        [[ $(plutil -extract "$key" raw "$plist") == $(plutil -extract "$key" raw "$app/Contents/Info.plist") ]]
    done
    arches=$(lipo -archs "$extension/Contents/MacOS/PaperDeckWidget")
    [[ "$arches" == *arm64* && "$arches" == *x86_64* ]]
    echo "PASS embedded universal WidgetKit extension, signature and versions"
fi
