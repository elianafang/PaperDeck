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
        for site in Portal.managed {
            let error = SubmissionRefreshStatus.failed("要求安全验证，请点 ↗ 在官网完成")
            guard error.loginAction(for:site.rawValue)?.site == site,
                  SubmissionRefreshStatus.succeeded().loginAction(for:site.rawValue) == nil else {
                throw SubmissionReadError("Wrong recovery action for "+site.rawValue)
            }
        }
        print("PASS verification prompts are routed to the correct portal")
        try await IEEEStore.verifyBackground()
        try await PaperStore.verifySilentRefresh()
        try await IEEEStore.verifySilentPublishers()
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
cat source/PaperRefresh.swift tools/verify-conference-background.swift > "$stage/PaperRefresh.swift"
sed 's/^private extension SubmissionRefreshStatus {/extension SubmissionRefreshStatus {/' source/PaperTable.swift > "$stage/PaperTable.swift"
cp source/{IEEEPublishing,CMTPortal,PublisherPortal,SpringerPortal}.js "$stage"
files=(source/[A-Z]*.swift)
files=(${files:#source/PaperRefresh.swift})
files=(${files:#source/PaperTable.swift})
swiftc -module-cache-path "$stage/modules" "$stage/main.swift" "$stage/PaperTable.swift" ${files:#source/IEEEStore.swift} "$stage/IEEEStore.swift" "$stage/PaperRefresh.swift" -o "$stage/check"
"$stage/check" "$stage"
