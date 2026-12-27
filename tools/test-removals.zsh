#!/bin/zsh
# Exercise the Mac stores without running the app, contacting a portal or using real caches.
set -euo pipefail
cd "${0:A:h:h}"
d=$(mktemp -d /private/tmp/paperdeck-removal.XXXXXXXX)
trap 'rm -rf "$d"' EXIT
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$d/main.swift"
echo 'try MainActor.assumeIsolated { try verifySubmissionRemoval(URL(fileURLWithPath:CommandLine.arguments[1])) }' >> "$d/main.swift"
xcrun swiftc -module-cache-path "$d/modules" "$d/main.swift" source/[A-Z]*.swift tools/verify-removals.swift -o "$d/check"
"$d/check" "$d"
