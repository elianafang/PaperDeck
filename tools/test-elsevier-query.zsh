#!/bin/zsh
# Native WebKit fixtures only. No app launch, network requests or user records.
set -euo pipefail
cd "${0:A:h:h}"
d=$(mktemp -d /private/tmp/paperdeck-query.XXXXXXXX)
trap 'rm -rf "$d"' EXIT
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$d/main.swift"
cat >> "$d/main.swift" <<'SWIFT'
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await verifyElsevierQuery()
        exit(0)
    } catch {
        print("FAIL",error.localizedDescription)
        exit(1)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 55) { print("FAIL timeout"); exit(1) }
app.run()
SWIFT
xcrun swiftc -module-cache-path "$d/modules" "$d/main.swift" source/[A-Z]*.swift tools/verify-elsevier-query.swift -o "$d/check"
"$d/check" "$d" "$@"
