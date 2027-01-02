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
    let report = try await load("""
        <div data-cy="details-manuscript-title">Adaptive vibration control for precision sensing systems</div>
        <div>更新时间：<span>2026年12月29日</span></div>
        <div data-cy="details-manuscript-status">当前进度：Under Review</div>
        <div>评审完成：<span>0</span></div><div>接受评审邀请：1</div>
        <div>发出评审邀请*：1</div><div>*此为系统记录的邀请数，仅供参考。</div>
        <div data-cy="details-manuscriptnumber">Manuscript Number \(draft.number)</div>
        <div data-cy="details-journalname">期刊：Measurement</div>
        <div>提交日期</div><div>2026年9月16日</div>
        """,url:address)
    let (_, full) = try await report.waitForPaper(.init(number:draft.number),reader:script,direct:true,verify:{})
    report.stop()
    let decoded = try JSONDecoder().decode(ElsevierPaper.self,from:JSONEncoder().encode(full))
    try check(decoded.number == draft.number && decoded.publication == "Measurement" && decoded.status == "Under Review"
              && ElsevierPaper.calendarDay(decoded.submittedOn) == "2026-09-16"
              && decoded.progress == .init(updated:"2026-12-29",completed:"0",accepted:"1",invited:"1"),
              "Elsevier status details, dates or zero lost")
    print("PASS Elsevier progress and publication dates")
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

    let jar = WKWebsiteDataStore.nonPersistent()
    let first = Session(dataStore: jar), second = Session(dataStore: jar)
    try check(first.web.configuration.websiteDataStore === second.web.configuration.websiteDataStore &&
              !jar.isPersistent && Session().web.configuration.websiteDataStore !== jar, "query session isolation")
    first.stop()
    second.stop()
    // Keep large, opaque IDs as text across verification, cache reload and a direct recheck.
    let statusURL = ElsevierLinks.chinaURL("1234567890123456789")!
    let gated = try await load(form("""
      document.body.innerHTML='<div class="geetest_panel">Widget<br>Fixture</div>';
      setTimeout(()=>{
        history.replaceState({},'', '\(statusURL.absoluteString)&utm_source=query');
        document.body.innerHTML=\u{60}\(detail(draft.number))\u{60};
      },1200);
    """))
    var shown = 0
    let (verifiedURL, verified) = try await gated.waitForPaper(draft, reader:script, direct:false) { shown += 1 }
    let sent = try await gated.web.evaluateJavaScript("window.calls") as? Int
    try check(shown == 1 && sent == 1 && verified.number == draft.number, "resume without resubmission prompts=\(shown) submits=\(sent ?? -1)")
    try check(verifiedURL == statusURL, "result URL lost or rounded during verification")
    gated.stop()
    print("PASS shared ephemeral session and visible challenge → one submit, one prompt, automatic resume")

    let retired = URL(string:"https://track.authorhub.elsevier.com/?uuid="+UUID().uuidString)!
    let previous = ElsevierEntry(trackingURL:retired, paper:result, updatedAt:Date(), error:"legacy error")
    let demo = dir.appendingPathComponent("legacy.json")
    try JSONEncoder().encode([previous,ElsevierEntry(trackingURL:retired)]).write(to:demo)
    let tracker = ElsevierStore(cache:demo, defaults:prefs)
    try check(!tracker.busy && tracker.papers.count == 1 && tracker.entries.first?.trackingURL == ElsevierLinks.query &&
              tracker.entries.first?.error == nil && tracker.updatedAt == previous.updatedAt, "legacy record migration")
    do {
        try tracker.importPapers([result], from:retired)
        throw SubmissionReadError("retired URL accepted")
    } catch let problem as SubmissionReadError where problem.message.contains("稿号查询") {}
    try tracker.importPapers([result], from:address)
    try check(tracker.entries.count == 1 && tracker.entries.first?.trackingURL == address, "duplicate after recheck")
    try check(!String(contentsOf:demo,encoding:.utf8).contains("authorhub"), "old tracker was persisted")
    print("PASS no legacy requests, records preserved, query replaces retired address without duplication")

    let verifiedCache = dir.appendingPathComponent("verified.json")
    let verifiedStore = ElsevierStore(cache:verifiedCache,defaults:prefs)
    try verifiedStore.importPapers([verified],from:verifiedURL)
    let restored = ElsevierStore(cache:verifiedCache,defaults:prefs)
    guard let recorded = restored.entries.first, recorded.trackingURL == statusURL else {
        throw SubmissionReadError("lost verified URL on restart")
    }
    let directPage = try await load(detail(draft.number),url:recorded.trackingURL)
    let (reused, refreshed) = try await directPage.waitForPaper(.init(number:draft.number),reader:script,direct:true) { shown += 1 }
    directPage.stop()
    try check(reused == statusURL && refreshed.number == draft.number && shown == 1, "unexpected repeated challenge")
    // A publisher redirect back to the query form is not permission to resubmit.
    let expired = try await load(form(""))
    try await expect(expired,"请重新填写通讯作者姓名查询。",direct:true)
    let replays = try await expired.web.evaluateJavaScript("window.calls") as? Int
    try check(replays == 0 && restored.entries.first?.trackingURL == statusURL,"expired lookup resubmitted or dropped data")
    print("PASS verified status URL preserved after restart, no second form submission on direct or expired lookup")

    // Run the scheduler against local HTML only, including its actual WebKit
    // handoff. Never create a normal query or show a window on the test desktop.
    let watchFile = dir.appendingPathComponent("monitor.json")
    let watch = ElsevierStore(cache:watchFile,defaults:prefs)
    try watch.importPapers([verified],from:statusURL)
    let nextHour = watch.updatedAt!.addingTimeInterval(3601)
    var reads = 0, prompts = 0, expansions = 0
    var handoff = false
    let imports = watch.didImport.sink { _ in expansions += 1 }
    defer { imports.cancel() }
    var active: ElsevierQuerySession?
    var response = detail(draft.number).replacingOccurrences(of:"With Editor",with:"Under Review")
    var baseURL = statusURL
    var dismiss = false
    watch.presentVerification = { panel in
        prompts += 1
        handoff = panel.verification === active?.web && panel.busy && panel.draft.number == draft.number
        if dismiss { panel.windowWillClose(Notification(name:NSWindow.willCloseNotification)) }
    }
    let readLocal: ElsevierStore.ReadResult = { session,input,url,verify in
        reads += 1
        try check(url == statusURL && input.number == draft.number && input.firstName.isEmpty &&
                  input.lastName.isEmpty && !input.consent,"unsafe monitoring input")
        active = session
        session.web.loadHTMLString(csp+response,baseURL:baseURL)
        let output = try await session.waitForPaper(input, reader:script, direct:true, verify:verify)
        return output
    }
    watch.readResult = readLocal
    watch.canInteract = { false }
    try check(watch.refresh(automatic:true,now:nextHour) == nil,"locked desktop")
    watch.canInteract = { true }
    prefs.set(false,forKey:SubmissionClock.preference)
    try check(watch.refresh(automatic:true,now:nextHour) == nil,"disabled monitoring")
    prefs.set(true,forKey:SubmissionClock.preference)
    try check(watch.refresh(automatic:true) == nil && reads == 0,"premature monitoring")
    let pending = watch.refresh(automatic:true,now:nextHour)
    try check(pending != nil && watch.refresh(automatic:false) == nil, "duplicate request")
    await pending?.value
    try check(watch.papers.first?.status == "Under Review" && !watch.busy && reads == 1 &&
              prompts == 0 && expansions == 0 && watch.refresh(automatic:true,now:nextHour) == nil,
              "quiet refresh or hourly deduplication")
    print("PASS saved result on hourly schedule, no form, no duplicate, no foreground, unlock and preference gates")

    response = """
        <div>请完成安全验证</div>
        <script>setTimeout(()=>document.body.innerHTML=\u{60}\(detail(draft.number))\u{60},1250);</script>
        """
    await watch.refresh(automatic:false)?.value
    try check(prompts == 1 && reads == 2 && handoff && watch.papers.first?.status == "With Editor" &&
              !watch.busy && expansions == 0, "did not resume in the challenged web view")
    let goodDate = watch.updatedAt
    response = "<div>请完成安全验证</div>"
    dismiss = true
    await watch.refresh(automatic:true,now:nextHour.addingTimeInterval(3601))?.value
    try check(prompts == 2 && reads == 3 && watch.entries.first?.pause == .verification &&
              watch.updatedAt == goodDate && !watch.busy,"dismissal lost result or failed to pause")
    let restarted = ElsevierStore(cache:watchFile,defaults:prefs)
    restarted.canInteract = { true }
    restarted.readResult = readLocal
    restarted.presentVerification = { _ in prompts += 1 }
    try check(restarted.refresh(automatic:true,now:nextHour.addingTimeInterval(86400)) == nil &&
              restarted.refresh(automatic:false) == nil && !restarted.canRefresh &&
              restarted.entries.first?.pause == .verification,"dismissal repeated after restart")
    response = detail(draft.number)
    await restarted.refresh(automatic:false,only:restarted.entries[0])?.value
    try check(restarted.canRefresh && reads == 4 && prompts == 2,"explicit resumption failed")
    print("PASS same-page challenge handoff, dismissal persists across restart, explicit resume")

    // Two gated papers in one round may interrupt the user only once. A
    // completed paper and a record without a verified result must stay untouched.
    let batchFile = dir.appendingPathComponent("batch.json")
    func samplePaper(_ number:String, status:String = "Under Review") -> ElsevierPaper {
        ElsevierPaper(title:"Fixture "+number,status:status,number:number,publication:"Demo",
                      firstAuthor:nil,correspondingAuthor:nil,submittedOn:nil,reviewsCompleted:nil,
                      reviewsAccepted:nil,reviewsInvited:nil,lastReviewActivity:nil)
    }
    let batchStore = ElsevierStore(cache:batchFile, defaults:prefs)
    for n in ["one","two"] {
        try batchStore.importPapers([samplePaper(n)], from:ElsevierLinks.chinaURL(n)!)
    }
    try batchStore.importPapers([samplePaper("accepted",status:"Accepted")],from:ElsevierLinks.chinaURL("accepted")!)
    try batchStore.importPapers([samplePaper("manual")],from:ElsevierLinks.query)
    batchStore.canInteract = { true }
    var shownNumbers = [String](), requestedNumbers = [String]()
    batchStore.presentVerification = { view in shownNumbers.append(view.draft.number) }
    batchStore.readResult = { session,input,url,verify in
        requestedNumbers.append(input.number)
        try verify()
        return (url,samplePaper(input.number,status:"With Editor"))
    }
    await batchStore.refresh(automatic:true,now:Date().addingTimeInterval(3700))?.value
    try check(requestedNumbers == ["one","two"] && shownNumbers == ["one"] &&
              batchStore.entries.first(where:{$0.paper?.number == "two"})?.pause == .verification &&
              batchStore.papers.count == 4, "multiple prompts or monitored a finished/manual submission")
    print("PASS two challenges in one round show one prompt and skip finished/manual papers")

    let recovering = ElsevierStore(cache:dir.appendingPathComponent("retry.json"),defaults:prefs)
    for n in ["transient","healthy"] {
        try recovering.importPapers([samplePaper(n)], from:ElsevierLinks.chinaURL(n)!)
    }
    var attempts = [String]()
    recovering.canInteract = { true }
    recovering.presentVerification = { _ in preconditionFailure("unexpected retry verification popup") }
    recovering.readResult = { _,input,url,verify in
        attempts.append(input.number)
        switch attempts.count {
        case 1: throw SubmissionReadError("网站返回 HTTP 502")
        case 3: throw SubmissionReadError("连接网站超时")
        case 4: try verify()
        default: break
        }
        return (url,samplePaper(input.number,status:"With Editor"))
    }
    let scheduled = Date().addingTimeInterval(3700)
    await recovering.refresh(automatic:true,now:scheduled)?.value
    try check(attempts == ["transient","healthy"] && recovering.nextRetry?.number == 1 &&
              recovering.papers.count == 2 && recovering.refresh(automatic:true,now:scheduled.addingTimeInterval(59)) == nil,
              "unexpected initial retry interval")
    await recovering.refresh(automatic:true,now:scheduled.addingTimeInterval(60))?.value
    try check(attempts.last == "transient" && attempts.count == 3 && recovering.nextRetry?.number == 2,
              "healthy paper rechecked or wrong retry count")
    await recovering.refresh(automatic:true,now:scheduled.addingTimeInterval(240))?.value
    try check(attempts.count == 4 && recovering.nextRetry == nil &&
              recovering.entries.first(where:{$0.paper?.number == "transient"})?.pause == .verification,
              "challenge was not paused on a silent retry")
    print("PASS only failed Elsevier result retried, healthy result kept, challenge stops backoff")

    let savedTime = restarted.updatedAt
    response = form("")
    baseURL = ElsevierLinks.query
    await restarted.refresh(automatic:false)?.value
    let replayed = try await active?.web.evaluateJavaScript("window.calls") as? Int
    try check(replayed == 0 && restarted.entries.first?.pause == .query &&
              restarted.updatedAt == savedTime && !restarted.canRefresh,"expired page replayed the form")
    try restarted.importPapers([verified],from:statusURL)
    baseURL = statusURL
    response = "<div>访问过于频繁</div>"
    await restarted.refresh(automatic:false)?.value
    try check(restarted.refresh(automatic:false) == nil && reads == 6 && prompts == 2,"cooldown ignored")
    let throttledStore = ElsevierStore(cache:watchFile,defaults:prefs)
    throttledStore.readResult = readLocal
    try check(throttledStore.refresh(automatic:false) == nil, "cooldown lost after restart")
    print("PASS expired pages need explicit query, no form replay, publisher cooldown across restart")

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
