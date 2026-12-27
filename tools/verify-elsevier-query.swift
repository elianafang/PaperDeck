import AppKit
import WebKit
import SwiftUI

@MainActor
func verifyElsevierQuery() async throws {
    typealias Session = ElsevierQuerySession
    let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let script = try String(contentsOfFile: "source/ElsevierPortal.js", encoding: .utf8)
    let address = ElsevierLinks.chinaURL("fixture")!
    let draft = ElsevierQueryInput(number: "ELS-D-23-11627R1", lastName: "O'Neil", firstName: "Anna Lee", consent: true)
    func check(_ ok: Bool, _ reason: String) throws {
        if !ok { throw SubmissionReadError(reason) }
    }
    var invalid = draft
    invalid.consent = false
    try check(!invalid.valid && draft.valid, "consent")
    invalid = draft
    invalid.lastName = "  "
    try check(!invalid.valid, "blank field")
    try check(!draft.matches("ELS-D-23-11627R2") && !draft.matches("ELS-D-23-11627"), "different result")
    try check(Session.permits(address) && Session.permits(ElsevierLinks.query), "allowed URL")
    for url in ["http://webapps.elsevier.cn/st-wechat/manuscript-query",
                "https://webapps.elsevier.cn.example.org/st-wechat/manuscript-query",
                "https://webapps.elsevier.cn/st-wechat/account"] {
        try check(!Session.permits(URL(string:url)!), "untrusted URL")
    }
    print("PASS consent, required fields, identity and trusted destinations")

    let csp = """
    <!DOCTYPE html><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; form-action 'none'">
    """
    func load(_ body: String, url: URL = ElsevierLinks.query) async throws -> Session {
        let session = Session()
        session.web.loadHTMLString(csp + body, baseURL: url)
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if !session.web.isLoading, session.web.url == url { return session }
        }
        throw SubmissionReadError("fixture page did not load")
    }
    func detail(_ number: String) -> String {
        """
        <div data-cy="details-manuscript-title">Example paper</div>
        <div data-cy="details-manuscript-status">当前进度：With Editor</div>
        <div data-cy="details-manuscriptnumber">Manuscript Number: \(number)</div>
        <div data-cy="details-journalname">期刊：Demo</div>
        <div data-cy="details-amount-reviewersInvited">4</div>
        <div data-cy="details-amount-reviewersAccepted">3</div>
        <div data-cy="details-amount-reviewersCompleted">2</div>
        """
    }
    func form(_ outcome: String) -> String {
        """
        <input id=manuscriptNumber data-cy=query-input-number>
        <input id=lastName data-cy=query-input-last-name>
        <input id=firstName data-cy=query-input-first-name>
        <input type=checkbox data-cy=query-checkbox-terms>
        <a data-cy=query-link-terms href="\(Session.terms)">Terms</a>
        <a data-cy=query-link-privacy href="\(Session.privacy)">Privacy</a>
        <button id=query data-cy=query-button-submit disabled>查询</button>
        <script>
        const [id,last,first,terms]=document.querySelectorAll('input');
        const btn=document.querySelector('button');
        window.calls=0;
        terms.onchange=()=>{btn.disabled=!(terms.checked && id.value && last.value && first.value)};
        btn.onclick=()=>{
          window.calls++;
          window.fields=[id.value,last.value,first.value];
          \(outcome)
        };
        </script>
        """
    }
    func expect(_ session: Session, _ expected: String, direct: Bool = false) async throws {
        defer { session.stop() }
        do {
            _ = try await session.waitForPaper(draft, reader: script, direct: direct, verify: {})
        } catch let error as SubmissionReadError {
            try check(error.message == expected, "expected [\(expected)], got [\(error.message)]")
            return
        }
        throw SubmissionReadError("unexpected success")
    }

    let cache = dir.appendingPathComponent("demo.json")
    let suite = "paperdeck-query-" + UUID().uuidString
    let prefs = UserDefaults(suiteName:suite)!
    defer { prefs.removePersistentDomain(forName:suite) }
    prefs.set(false,forKey:SubmissionAlerts.key)
    let store = ElsevierStore(cache: cache,defaults:prefs)
    var revealed: [String] = []
    let observation = store.didImport.sink { revealed.append($0.id) }
    defer { observation.cancel() }
    for suffix in ["R1", "R2"] {
        var input = draft
        input.number = "ELS-D-23-11627" + suffix
        let session = try await load(form("""
          setTimeout(()=>{
            history.replaceState({},'', '\(address.absoluteString)&utm_source=test');
            document.body.innerHTML=\u{60}\(detail(input.number))\u{60};
          },750);
        """))
        defer { session.stop() }
        var prompt = false
        let (link, paper) = try await session.waitForPaper(input, reader:script, direct:false) { prompt = true }
        let count = try await session.web.evaluateJavaScript("window.calls") as? Int
        let fields = try await session.web.evaluateJavaScript("window.fields") as? [String]
        try check(fields == [input.number, input.lastName, input.firstName], "input changed")
        try check(!prompt && count == 1 && link == address, "single background submit")
        try check(paper.number == input.number && paper.reviewsCompleted == "2", "parsed result")
        try store.importPapers([paper], from: link)
        try check(store.entries.count == 1 && store.papers.first?.number == input.number, "revision merge")
        try check(revealed.last == store.entries.first?.id, "main view target")
        print("PASS \(suffix) unchanged, one submit, parsed and saved, dashboard event")
    }
    let saved = try String(contentsOf: cache, encoding: .utf8)
    try check(!saved.contains("O'Neil") && !saved.contains("Anna Lee") && !saved.contains("utm_source"), "private draft persisted")
    let loaded = ElsevierStore(cache: cache)
    try check(loaded.papers.first?.number == "ELS-D-23-11627R2", "cache recovery")

    for (style, message) in [
        ("ant-message-error", "未查询到稿件，请核对您输入的信息。"),
        ("ant-form-item-explain-error", "请核对 Manuscript Number。"),
        ("ant-modal-body", "查询失败，请确认通讯作者的姓名。"),
        ("", "未找到您的论文，请稍后再次尝试。"),
        ("ant-alert-warning", "查询次数过多，请明天再试。")
    ] {
        let page = try await load(form("document.body.innerHTML='<div class=\"\(style)\">\(message)</div>';"))
        var limits = 0
        page.onLimit = { _ in limits += 1 }
        try await expect(page, message)
        try check(limits == (style == "ant-alert-warning" ? 1 : 0), "rate limits")
    }
    let recheck = try await load(detail(draft.number), url:address)
    let (_, result) = try await recheck.waitForPaper(.init(number:draft.number), reader:script, direct:true, verify:{})
    try check(result.number == draft.number, "saved status recheck lost suffix")
    recheck.stop()
    let changed=detail(draft.number).replacingOccurrences(of:">4</div>",with:">5+</div>")
        .replacingOccurrences(of:">3</div>",with:">4</div>")
        .replacingOccurrences(of:">2</div>",with:">3</div>")
    let updated = try await load(changed,url:address)
    let (_, row) = try await updated.waitForPaper(.init(number:draft.number),reader:script,direct:true,verify:{})
    updated.stop()
    let notices=SubmissionChange.differences([result.alertRow],[row.alertRow])
    let content=SubmissionNotice.content("Elsevier",changes:notices)
    try check(content?.body==draft.number+" · 邀请审稿 4 → 5+ · 接受审稿 3 → 4 · 完成审稿 2 → 3","review changes did not reach notification")
    print("PASS WebKit reviewer count fields → one notification without a status change")
    let wrong = try await load(detail("ELS-D-23-11627R2"), url:address)
    try await expect(wrong, "返回的稿号不一致，未保存本次结果。", direct:true)
    let blocked = try await load(form("").replacingOccurrences(of: Session.terms, with: "https://example.org/"))
    try await expect(blocked, "官网查询页面暂时不可用，请稍后再试。")
    let calls = try await blocked.web.evaluateJavaScript("window.calls") as? Int
    try check(calls == 0, "untrusted consent links")
    print("PASS exact website messages, cooldown, mismatched paper and changed terms")

    let manual = try await load(form("document.body.innerHTML='<div>请完成安全验证</div>';"))
    var challenges = 0
    let task = Task { @MainActor in
        try await manual.waitForPaper(draft, reader:script, direct:false) { challenges += 1 }
    }
    try await Task.sleep(nanoseconds: 1_800_000_000)
    task.cancel()
    do {
        _ = try await task.value
        throw SubmissionReadError("cancelled query unexpectedly succeeded")
    } catch is CancellationError {}
    manual.stop()
    try check(challenges == 1, "verification prompt")
    try check(try String(contentsOf:cache,encoding:.utf8) == saved && revealed.count == 2, "record changed after failure")
    print("PASS verification handoff, cancellation, no data loss or name persistence")

    if CommandLine.arguments.count == 3 {
        let model = ElsevierQueryWindow()
        model.draft = draft
        let host = NSHostingView(rootView: ElsevierQueryForm(model:model).background(Color(nsColor: .windowBackgroundColor)))
        let rect = NSRect(origin:.zero, size:ElsevierQueryForm.size)
        let win = NSWindow(contentRect:rect, styleMask:[.titled,.closable], backing:.buffered, defer:false)
        win.appearance = NSAppearance(named: .aqua)
        win.contentView = host
        host.frame = rect
        try await Task.sleep(nanoseconds:200_000_000)
        win.makeFirstResponder(nil)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in:rect)!
        host.cacheDisplay(in:rect, to:rep)
        let output = URL(fileURLWithPath:CommandLine.arguments[2])
        try rep.representation(using:.png,properties:[:])!.write(to:output)
        model.canRequest = { false }
        model.submit()
        try check(!model.busy && !model.message.isEmpty && model.draft.number == draft.number &&
                  model.draft.lastName == draft.lastName && model.draft.firstName == draft.firstName, "retry draft")
        try await Task.sleep(nanoseconds:150_000_000)
        host.layoutSubtreeIfNeeded()
        host.cacheDisplay(in:rect, to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:output.deletingPathExtension().appendingPathExtension("error.png"))
    }
}
