#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
lab=${1:?isolated directory containing dependencies}
cp Reader.mjs "$lab/"
"$lab/node_modules/.bin/esbuild" "$lab/Reader.mjs" --bundle --platform=browser --target=es2020 --format=cjs --outfile="$lab/Reader.cjs"
swiftc -module-cache-path "$lab/modules" Snapshot.swift Fixture.swift -o "$lab/producer"
node Test.cjs "$lab/producer" "$lab/Reader.cjs"
