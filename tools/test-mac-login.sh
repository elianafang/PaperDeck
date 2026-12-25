#!/bin/zsh
# Run only in a logged-in test session. Uses a fresh random Keychain item, removed on exit.
set -euo pipefail
cd "${0:A:h:h}"
d=$(mktemp -d /private/tmp/paperdeck-login.XXXXXXXX)
function cleanup_login_fixture {
    if [[ -f "$d/automatic-login.v1" ]]; then "$d/check" "$d" --remove || return 1; fi
    rm -rf "$d"
}
trap cleanup_login_fixture EXIT
python3 - "$d" <<'STUB'
import sys,pathlib
s=pathlib.Path("source/PasswordProtection.swift").read_text()
s=s[:s.index("        let id = Bundle.main")]+ '        return URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture")\n'+s[s.index("    }\n    let file: URL"):]
(pathlib.Path(sys.argv[1])/"fixture.swift").write_text(s)
STUB
swiftc -module-cache-path "$d/modules" source/{SubmissionRefresh,PortalLogin,MacAutoLogin}.swift "$d/fixture.swift" tools/verify-mac-login.swift -o "$d/check"
if [[ ${1:-} == --springer-session ]]; then
    "$d/check" "$d" --springer-session
    exit 0
fi
"$d/check" "$d" --create
"$d/check" "$d" --browser
"$d/check" "$d" --restart
"$d/check" "$d" --remove
