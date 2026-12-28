#!/bin/zsh
# Local-only fixture runner. Optional $1 is a local copy of the public CMT login
# page, stripped of its scripts and external resources before WebKit loads it.
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d /private/tmp/paperdeck-cmt.XXXXXXXX)
trap 'rm -rf "$d"' EXIT
if [[ $# -gt 0 ]]; then
    python3 - "$1" "$d/login.html" <<'PY'
import sys,re,pathlib
s=pathlib.Path(sys.argv[1]).read_text()
form=re.search(r'<form [^>]*id="loginForm".*?</form>',s,re.S)[0]
assert not re.search(r'<(script|iframe|link|style|img)\b', form, re.I)
pathlib.Path(sys.argv[2]).write_text(form)
PY
fi
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$d/main.swift"
cat >> "$d/main.swift" <<'SWIFT'
let offlineApp = NSApplication.shared
offlineApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do { try await checkCMT(URL(fileURLWithPath:CommandLine.arguments[1])); exit(0) }
    catch { print("FAIL", error); exit(1) }
}
offlineApp.run()
SWIFT
xcrun swiftc -module-cache-path "$d/modules" "$d/main.swift" source/[A-Z]*.swift tools/verify-cmt.swift -o "$d/test"
"$d/test" "$d"
