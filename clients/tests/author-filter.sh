#!/bin/zsh
# Run the generated UI for each target with in-memory WebKit storage and mock native bridges.
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/paperdeck-webroles.XXXXXX")
trap '[[ -z "${server:-}" ]] || kill "$server" 2>/dev/null || true; rm -rf "$stage"' EXIT
swiftc -module-cache-path "$stage/modules" tests/AuthorFilter.swift -o "$stage/check"
for client in android windows; do
    python3 -B tools/prepare.py "$client" "$stage/run/$client/assets"
done
python3 -B tools/prepare.py ios "$stage/ios"
mv "$stage/ios/ui" "$stage/run/ios"
python3 -B tools/prepare.py web "$stage/run/web"
cd "$stage/run"
python3 -m http.server 49547 --bind 127.0.0.1 > "$stage/http.log" 2>&1 &
server=$!
sleep 0.7
kill -0 "$server"
"$stage/check" http://127.0.0.1:49547
