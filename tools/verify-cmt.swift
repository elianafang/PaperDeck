import WebKit
import AppKit

@MainActor func checkCMT(_ dir:URL) async throws {
    let suite="PaperDeck.CMT.Fixture."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defaults.set(false,forKey:SubmissionAlerts.key)
    defer { defaults.removePersistentDomain(forName:suite) }
    func check(_ value:Bool, _ reason:String) throws {
        if !value { throw SubmissionReadError(reason) }
    }
    let config=WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let view=WKWebView(frame:NSRect(x:0,y:0,width:1010,height:730),configuration:config)
    let script="return (\n"+(try String(contentsOfFile:"source/CMTPortal.js",encoding:.utf8))+"\n)"
    func page(_ html:String,_ path:String) async throws -> CMTConsole {
        let url=URL(string:path,relativeTo:CMTConsole.home)!.absoluteURL
        view.loadHTMLString("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none';style-src 'unsafe-inline';form-action 'none'\">"+html,baseURL:url)
        for _ in 0..<80 {
            try await Task.sleep(for:.milliseconds(75))
            if view.isLoading || view.url != url {continue}
            guard let text=try await view.callAsyncJavaScript(script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String else {break}
            return try JSONDecoder().decode(CMTConsole.self,from:Data(text.utf8))
        }
        throw SubmissionReadError("offline WebKit fixture timed out")
    }
    let login=PortalLogin(.cmt,defaults:defaults)
    let signIn="/User/Login?ReturnUrl=%2F"
    try check(Portal.managed.count==Set(Portal.managed.map(\.storeID)).count,"store IDs")
    let form=(try? String(contentsOf:dir.appendingPathComponent("login.html"),encoding:.utf8)) ??
        #"<form id="loginForm" method="post"><input id="emailTextbox"><input type="password" id="passwordTextbox"><button type="submit">Log In</button></form>"#
    let secret=AccountSecret(account:"fixture@example.invalid",password:"offline-test-only")
    login.apply(secret,automatic:true)
    login.begin()
    try check(try await page(form,signIn).kind == .login,"login detection")
    _=try await view.evaluateJavaScript("window.n=0;document.addEventListener('submit',e=>{e.preventDefault();window.n++},true);void 0")
    try await login.advance(view)
    try await login.advance(view)
    let ok=try await view.evaluateJavaScript("window.n===1 && emailTextbox.value==='fixture@example.invalid' && passwordTextbox.value==='offline-test-only'")
    try check(ok as? Bool == true,"expected exactly one matching form submit")
    login.signedIn()
    login.begin()
    let unsafe=form.replacingOccurrences(of:"<form ",with:"<form action=\"https://invalid.example/\" ")
    _=try await page(unsafe,signIn)
    try await login.advance(view)
    try check(!login.attempted,"cross-origin form")
    for url in ["http://cmt3.research.microsoft.com/User/Login","https://cmt3.research.microsoft.com.invalid/User/Login","https://cmt3.research.microsoft.com:987/User/Login","https://cmt3.research.microsoft.com/User/ResetPassword"] {
        try check(!Portal.cmt.passwordPage(URL(string:url)!),"unexpected credential origin")
    }
    _=try await page(form+"<input autocomplete='one-time-code'>",signIn)
    do { try await login.advance(view) } catch {}
    try check(login.paused && !login.attempted && login.needsAttention,"manual verification")
    print("PASS CMT WebKit login, one submission, origin and verification guards")
    let table="""
    <h2>Conference List</h2><ul><li class="active"><a>My Conferences (2)</a></li><li><a>All Conferences</a></li></ul>
    <table><thead><tr><th>Name</th><th>External URL</th></tr></thead><tbody>
    <tr><td><a href="/A2027/">A</a></td><td><a href="/Other">Other</a></td></tr>
    <tr><td><a href="/B2027">B</a></td></tr>
    <tr><td><a href="https://bad.example/B2027">Unsafe</a></td></tr>
    <tr><td><a href="/User/Logout">Account</a></td></tr>
    </tbody></table>
    """
    let list=try await page(table,"/Conference/List")
    try check(list.targetSites(previous:[])==["A2027","B2027"] && list.partial==false,"conference discovery")
    try check(try await page(table.replacingOccurrences(of:"class=\"active\"",with:""),"/Conference/List").kind == .selectMine,"all conferences")
    let author="""
    <h2>Author Console</h2><div>1 - 1 of 1</div>
    <table><thead><tr><th>Paper ID</th><th>Title</th><th>Files</th><th>Actions</th></tr>
    <tr><th><input placeholder='e.g. &lt;3'></th><th><input placeholder='filter...'></th></tr></thead>
    <tbody><tr><td><a>7</a></td><td><strong>Mercury</strong><br><a>Show abstract</a></td>
    <td>Submission files</td><td><a>Withdraw Submission</a><a>Delete Submission</a></td></tr></tbody></table>
    """
    let first=try await page(author,"/A2027/Submission/Index")
    try check(first.kind == .author && first.rows?.first?.title=="Mercury" && first.rows?.first?.status == nil,"action versus decision")
    try check(try await page(author,"https://invalid.example/A2027").kind == .untrusted,"origin")
    try check(try await page(author.replacingOccurrences(of:"Author Console",with:"Reviewer Console"),"/A2027/").kind == .role,"reviewer console")
    try check(try await page(author.replacingOccurrences(of:"of 1",with:"of 4"),"/A2027").kind == .partial,"pagination")
    try check(try await page(author.replacingOccurrences(of:"placeholder='filter...'",with:"value='M'"),"/A2027").kind == .partial,"filters")
    try check((try? first.venue(expected:"B2027",previous:[])) == nil,"conference identity")
    print("PASS My Conferences, author-only table, actions, filters, pagination, cross-site guard")
    func verifyLayout(_ html:String,_ expected:CMTConsole.Waiting) async throws {
        _=try await page(html,"/A2027/Submission/Index")
        let values=try await view.callAsyncJavaScript(CMTConsole.diagnose,arguments:[:],in:nil,contentWorld:.defaultClient) as? [String]
        try check(values?.first==expected.rawValue && values?.count==14 &&
            values?.dropFirst().allSatisfy({$0=="0" || $0=="1"})==true,"unexpected CMT diagnostic")
    }
    try await verifyLayout("<h2>This conference is no longer available.</h2>",.archived)
    try await verifyLayout("<h2>Verify you are human</h2>",.verification)
    try await verifyLayout("<h2>Access denied</h2>",.denied)
    try await verifyLayout("<div>Reviewer Console</div>",.otherRole)
    try await verifyLayout("<div aria-busy='true'>Loading</div>",.loading)
    try await verifyLayout("<h2>Author Console</h2><table><tr><td>private fixture</td></tr></table>",.authorGrid)
    try await verifyLayout("<h2>Author Console</h2><p>Test</p>",.author)
    try await verifyLayout("<h1>Something went wrong</h1>",.error)
    try await verifyLayout("<div></div>",.blank)
    try await verifyLayout("<div>Confidential</div>",.unknown)
    print("PASS timeout classification without personal data")
    let decisions="""
    <h3>Author Console</h3><table><thead><tr><th>Submission ID</th><th>Paper Title</th><th>Status</th></tr></thead><tbody>
    <tr><td>7</td><td>Mercury</td><td>Accept (Oral)</td></tr>
    <tr><td>8</td><td>Jupiter</td><td>Under Review</td></tr>
    <tr><td>9</td><td>Saturn</td><td>Desk Reject</td></tr>
    <tr><td>10</td><td>Neptune</td><td>Withdrawn</td></tr>
    <tr><td>11</td><td>Venus</td><td>Not Accepted</td></tr></tbody></table>
    """
    let updated=try await page(decisions,"/A2027/")
    let second=try await page(author.replacingOccurrences(of:"Mercury",with:"Earth"),"/B2027/")
    let cache=dir.appendingPathComponent("cmt.json")
    func restored()->PaperStore {PaperStore(seed:Snapshot(date:"尚未同步",venues:[]),cache:cache,defaults:defaults,portal:.cmt)}
    let store=restored()
    var visits=[String]()
    try await store.syncCMT(list,readingWindow:false) { key,url in
        visits.append(url.absoluteString)
        return key=="A2027" ? first : second
    }
    try check(visits==["https://cmt3.research.microsoft.com/A2027/","https://cmt3.research.microsoft.com/B2027/"],"sequential conference navigation")
    guard case .succeeded=store.status else { throw SubmissionReadError("batch did not complete") }
    try check(store.snapshot.venues[0].papers?.first?.status == .pending,"omitted decision defaults to pending")
    for reason in [CMTConsole.Waiting.verification, .denied] {
        var count=0
        try await store.syncCMT(list,readingWindow:false) { _,_ in
            count+=1
            throw CMTConsole.Incomplete(reason:reason)
        }
        try check(count==1 && store.snapshot.venues.count==2,"halt on verification or denial")
    }
    let empty=try await page("<h2>Author Console</h2><p>No submissions</p>","/C2027/")
    let three=try await page(table.replacingOccurrences(of:"(2)",with:"(3)").replacingOccurrences(of:"</tbody>",with:"<tr><td><a href='/C2027'>C</a></td></tr></tbody>"),"/Conference/List")
    try await store.syncCMT(three,readingWindow:false) { key,_ in
        if key=="B2027" { throw CMTConsole.Incomplete(reason:.unknown) }
        return key=="C2027" ? empty : first
    }
    guard case .partial(let message)=store.status, message.contains("2/3") else {
        throw SubmissionReadError("confirmed empty conference was omitted")
    }
    try check(store.snapshot.venues.count==2,"empty or unknown page must not delete records")
    print("PASS empty consoles count as checked, unknown consoles preserve data, interruptions stop batch")
    let before=store.snapshot.venues[0].alertRows
    try check(SubmissionChange.differences([],before,hasBaseline:false).isEmpty,"first sync silent")
    try await store.syncCMT(list,readingWindow:false) { key,_ in
        if key=="B2027" { throw SubmissionReadError("unavailable") }
        return updated
    }
    guard case .partial=store.status else { throw SubmissionReadError("partial sync status") }
    try check(store.snapshot.venues[1].papers?.first?.title=="Earth","failure preserves other conference")
    print("PASS batch navigation, partial failure and preservation of previous results")
    try store.importCMT(updated,expected:"A2027",baseline:true)
    let venues=restored().snapshot.venues
    let after=venues[0].alertRows
    try check(venues.count==2 && venues[0].statistics.rejected==2 && venues[0].withdrawn==1,"history")
    try check(SubmissionChange.differences(before,after,hasBaseline:true).count==2 && SubmissionChange.differences(after,after,hasBaseline:true).isEmpty,"status/add notifications")
    let or=Venue(name:"Test",detail:"",console:"Test/Authors",pending:1,withdrawn:0,rejected:0,papers:[Paper(number:"7",title:"Mars",status:.pending,reviews:nil,averageRating:nil)])
    let merged=AccountDeck.merged([store.snapshot,store.snapshot,Snapshot(date:"",venues:[or])])
    let index=SubmissionIndex(venues:merged.venues,ieee:[],elsevier:[])
    try check(index.cmtTotals.total==3 && index.openReviewTotals.total==1 && index.totals.total==4,"platform counts")
    let widget=WidgetPapers(index,venues:merged.venues,journals:[],trackers:[])
    try check(widget.preview().listCount==4 && widget.all.filter{$0.platform=="CMT" && $0.sourceCount==3}.count==3,"widget grouping")
    let bytes=try PortableExport.data(venues:merged.venues,journals:[],trackers:[])
    try check(String(decoding:bytes,as:UTF8.self).contains("\"CMT\""),"portable source")
    let id=venues[0].attemptID(venues[0].papers![0])
    try check(try store.removeSubmission(id,mode:.permanent),"removal")
    try store.importCMT(updated,expected:nil,baseline:true)
    try check(restored().snapshot.venues.map(\.count)==[4,1],"isolation and persisted block")
    print("PASS scoped IDs, accounts, refresh, decisions, alerts, cache, deletion, widget, export")
    let cached=try Data(contentsOf:cache)
    try check(restored().connected,"confirmed session must survive restart")
    store.login.pause()
    store.login.apply(nil,automatic:false)
    try check(!store.connected && !store.login.paused && !store.login.dashboardConnected,"CMT deletion")
    // A legacy user already deleted their primary account before this upgrade.
    defaults.removeObject(forKey:"cmtDashboardConnected")
    let offline=restored()
    try check(!offline.connected && !offline.snapshot.venues.isEmpty,"cache-only migration")
    offline.refresh()
    try check(!offline.refreshing && !offline.login.visible,"manual refresh after deletion")
    offline.refresh(quiet:true)
    try check(!offline.refreshing && !offline.login.visible,"quiet refresh after restart")
    let localAccount=dir.appendingPathComponent("accounts.v1")
    let review=PaperStore(seed:Snapshot(date:"2026-01-12",venues:[or]),cache:dir.appendingPathComponent("review.json"),defaults:defaults)
    let ieee=IEEEStore(cache:dir.appendingPathComponent("ieee.json"),defaults:defaults)
    let springer=IEEEStore(portal:.springer,cache:dir.appendingPathComponent("springer.json"),defaults:defaults)
    let tracker=ElsevierStore(cache:dir.appendingPathComponent("tracker.json"),defaults:defaults)
    let publishers=PublisherStores()
    let deck=AccountDeck(review,ieee,springer,publishers,cmt:offline,accountFile:localAccount)
    let original=AccountDeck.current
    AccountDeck.current=deck
    defer {AccountDeck.current=original}
    func verifyDetached() throws {
        let visible=review.displaySnapshot.venues
        let unfiltered=review.combined().venues
        try check(visible.count==1 && unfiltered.count==1 && review.platformSnapshot(.cmt).venues.isEmpty,"hidden primary CMT in all views")
        let counts=SubmissionIndex(venues:visible,ieee:[],elsevier:[])
        let feeds=PanelFeed.list(counts,review,ieee,springer,tracker,publishers)
        let cmtFeed=feeds.first{$0.id=="cmt"}!
        try check(cmtFeed.records==0 && cmtFeed.historyCount==0 && !cmtFeed.showSection(filtered:false,showHistory:true),"hidden history")
        try check(!PanelFeed.updates(feeds).contains{$0.id=="cmt"} && counts.totals.total==1,"no CMT footer or counts")
        let papers=WidgetPapers(counts,venues:unfiltered,journals:[],trackers:[])
        try check(papers.preview().listCount==1 && !papers.all.contains{$0.platform=="CMT"},"hidden sidebar details")
        let export=try PortableExport.data(venues:unfiltered,journals:[],trackers:[])
        try check(!String(decoding:export,as:UTF8.self).contains("\"CMT\""),"hidden CMT in export")
        try check(try Data(contentsOf:cache)==cached,"account deletion must preserve papers")
    }
    try verifyDetached()
    var vault=try AccountVault.create("fixture-pass",at:localAccount)
    vault=try vault.saving(.init(cmt:secret))
    func reloadProfiles() {NotificationCenter.default.post(name:.init("PaperDeck.profiles"),object:[UUID]())}
    reloadProfiles()
    try check(!offline.login.enabled && review.platformSnapshot(.cmt).venues.count==2,"disabling startup refresh must keep the account")
    let profile=AccountVault.Profile(id:UUID(),portal:.cmt,name:secret.account,alias:"fixture",enabled:false)
    let path=dir.appendingPathComponent("Profiles")
    try FileManager.default.createDirectory(at:path,withIntermediateDirectories:true)
    let extraSnapshot=Snapshot(date:"2026-01-13",venues:[venues[1]])
    try JSONEncoder().encode(extraSnapshot).write(to:path.appendingPathComponent(profile.id.uuidString+".json"))
    vault=try vault.saving(.init(extras:[.init(profile:profile,secret:secret)]))
    reloadProfiles()
    try check(review.platformSnapshot(.cmt).venues.map(\.console)==[venues[1].console],"only remaining profile visible")
    try check(review.combined().venues.filter(\.isCMT).count==1,"no deleted primary in widget with extra profile")
    try vault.remove()
    reloadProfiles()
    try verifyDetached()
    print("PASS detached CMT hidden from dashboard, history, totals, footer, widget and export; startup off and other profile preserved")
    let other=PortalLogin(.cmt,defaults:defaults,accountID:UUID())
    other.apply(secret,automatic:true)
    try check(other.enabled && !offline.connected,"additional CMT must not re-enable primary")
    try await offline.syncCMT(first,readingWindow:true) { _,_ in throw SubmissionReadError("unexpected website request") }
    try check(offline.snapshot.venues.count==1 && review.platformSnapshot(.cmt).venues.count==1,"reconnection mixed in a former account")
    let oldFiles=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).filter{$0.lastPathComponent.hasPrefix("cmt-") && $0.pathExtension=="json"}
    try check(try oldFiles.count==1 && Data(contentsOf:oldFiles[0])==cached,"missing detached account archive")
    try check(offline.connected && restored().connected,"manual reconnection")
    offline.login.apply(nil,automatic:false)
    offline.login.apply(secret,automatic:true)
    try check(offline.connected && restored().connected,"re-add account")
    print("PASS removed CMT, legacy cache, manual/quiet refresh, restart, footer, multi-account, reconnect")
}
