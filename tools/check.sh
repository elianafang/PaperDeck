#!/bin/bash
# Exercise only fixtures and local assets. No portal login or publishing.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B tools/prepare-web.py
python3 -B clients/ios/prepare.py
node clients/tests/ios-ready.js
node clients/tests/safari.cjs
node clients/tests/wechat.cjs
node tools/test-portal.js
node clients/tools/test.js
node clients/tests/schedule.js
node clients/tests/languages.js
node clients/tests/detection.js site
for f in site/app.js site/*/app.js site/app/*.js site/feedback/form.js source/CMTPortal.js source/IEEEPortal.js source/IEEEPublishing.js source/SpringerPortal.js source/ElsevierPortal.js; do
    node --check "$f"
done
# OpenReviewPortal runs as an async function body inside the web view.
node -e 'new (Object.getPrototypeOf(async function(){}).constructor)("consoleID",require("fs").readFileSync("source/OpenReviewPortal.js","utf8"))'
