#!/bin/zsh
# Exercise the real AppKit preferences with inert stores and a disposable file.
set -euo pipefail
cd "${0:A:h:h}/source"
d=$(mktemp -d "${TMPDIR:-/tmp}/paperdeck-preferences.XXXXXX")
trap 'rm -rf "$d"' EXIT
python3 - "$d" <<'PY'
from pathlib import Path
import sys
d=Path(sys.argv[1])
(d/'release-notes.json').write_bytes(Path('release-notes.json').read_bytes())
log=Path('ChangeLog.swift').read_text().replace('NSApp.activate(ignoringOtherApps: true)','')
(d/'ChangeLog.swift').write_text(log.replace('panel.delegate = self','panel.alphaValue = 0; panel.delegate = self'))
s=Path("PasswordProtection.swift").read_text()
s=s[:s.index("        let id = Bundle.main")]+'''        return URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture.data")
'''+s[s.index("    }\n    let file: URL"):]
(d/'offline.swift').write_text(s)
s=(Path("Preferences.swift").read_text()+"\n"+Path("Correspondence.swift").read_text()).replace("UserDefaults.standard", 'UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!').replace('NSApp.activate(ignoringOtherApps:true)','').replace('panel.makeKeyAndOrderFront(nil)\n    }','panel.alphaValue=0;panel.makeKeyAndOrderFront(nil)\n    }')
s=s.replace("PortalLogin(p.portal,accountID:p.id)", 'PortalLogin(p.portal,defaults:UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!,accountID:p.id)')
main=Path('main.swift').read_text()
profile=main[main.index("enum AuthorRole:"):main.index("// Previous snapshots")].replace("UserDefaults.standard", 'UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!')
# Scope the notification toggle to the same test domain. Never prompt the tester.
s=s.replace("SubmissionAlerts.enabled","UserDefaults(suiteName:\"PaperDeckFixtures.\"+AccountVault.location.deletingLastPathComponent().lastPathComponent)!.bool(forKey:SubmissionAlerts.key)").replace("SubmissionAlerts.shared.requestAccess(onSave:true)",'print("PASS simulated notification request")')
(d/'prefs.swift').write_text(s+"\n"+profile)
PY
swiftc -module-cache-path "$d/modules" -D LOCAL_WIDGET "$d/ChangeLog.swift" ConferenceSchedule.swift SubmissionRefresh.swift PortalLogin.swift MacAutoLogin.swift Editing.swift "$d"/{offline,prefs}.swift ../tools/verify-preferences.swift -o "$d/uitest"
"$d/uitest" "$d"
"$d/uitest" "$d" --restart
"$d/uitest" "$d" --check-password-change
