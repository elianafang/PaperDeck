#!/bin/zsh
# Test the same model code used by each Mac target, without starting the app.
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/paperdeck-roles.XXXXXX")
trap 'rm -rf "$stage"' EXIT
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$stage/main.swift"
echo 'verifyRoles()' >> "$stage/main.swift"
xcrun swiftc -module-cache-path "$stage/modules" "$stage/main.swift" source/[A-Z]*.swift tools/verify-roles.swift -o "$stage/test"
"$stage/test"
