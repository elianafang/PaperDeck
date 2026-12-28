#!/bin/zsh
# An isolated WebKit store with local HTML, no production profiles or accounts.
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/paperdeck-ieee.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$stage/main.swift"
cat >>"$stage/main.swift" <<'SWIFT'
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        try await IEEEStore.verifyBackground()
        exit(0)
    } catch {
        print("FAIL",error)
        exit(1)
    }
}
app.run()
SWIFT
# Same-file extension for the test browser, without opening private properties in the app.
cat source/IEEEStore.swift tools/verify-ieee-background.swift > "$stage/IEEEStore.swift"
cp source/IEEEPublishing.js "$stage"
files=(source/[A-Z]*.swift)
swiftc -module-cache-path "$stage/modules" "$stage/main.swift" ${files:#source/IEEEStore.swift} "$stage/IEEEStore.swift" -o "$stage/check"
"$stage/check" "$stage"
