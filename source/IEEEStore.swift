import AppKit
import SwiftUI
import Combine
import WebKit

struct IEEEManuscript: Codable, TrackedSubmission {
    var byline: AuthorByline? = nil
    var number: String
    var title: String
    let status: String
    var bmjDirect: Bool? = nil
    var scholarSite: String? = nil
    var revision: String? = nil
    var reviewRound: String? = nil
    var statusUpdatedOn: String? = nil
    var reviewsInvited: String? = nil
    var reviewsAccepted: String? = nil
    var reviewsCompleted: String? = nil
    var scholarBase: String {
        number.replacingOccurrences(of:#"(?:[._-]r|(?<=\d)r)\d{1,3}$"#,with:"",options:[.regularExpression,.caseInsensitive]).lowercased()
    }
    var reviewVersion: String {
        [revision.map{"修订版 "+$0},reviewRound.map{"第 "+$0+" 轮评审"}].compactMap{$0}.joined(separator:" · ")
    }
    var submittedDay:String? {
        guard let submittedAt else {return nil}
        let formatter=ISO8601DateFormatter()
        formatter.formatOptions=[.withFullDate,.withDashSeparatorInDate]
        return formatter.string(from:Date(timeIntervalSince1970:submittedAt))
    }
    var scholarProgress: WidgetSnapshot.ElsevierProgress? {
        guard source=="ScholarOne" else {return nil}
        return .init(updated:statusUpdatedOn,completed:reviewsCompleted,accepted:reviewsAccepted,invited:reviewsInvited)
    }
    var publication: String
    let overview: URL?
    var authorRoles: [AuthorRole]? = nil
    var correspondingFromRule: Bool? = nil
    var submittedAt: Double? = nil  // Unix seconds, when supplied by the portal

    var retained: Bool? = nil
    var springer: Bool? = nil
    // Old IEEE and Springer snapshots predate the publisher field.
    var publisher: String? = nil
    var source: String { publisher ?? (springer == true ? "Springer Nature" : "IEEE") }
    var originalNumber: String? = nil
    var displayNumber: String { number.hasPrefix("pending:") ? "待分配稿号" : number }
    var boardID: String? {
        guard let overview, overview.host == "ieee.submission.researchexchange.com",
              overview.path.hasPrefix("/submission/submissionBoard/"),
              overview.pathComponents.count >= 4 else { return nil }
        return overview.pathComponents[3]
    }

    var alertRow: SubmissionChange {
        let active = category == .pending || category == .accepted
        return SubmissionChange(number:number,status:status,attemptID:attemptID,
                                reviews:ReviewCounts(invited:reviewsInvited,accepted:reviewsAccepted,completed:reviewsCompleted),
                                announceNew:active && retained != true,restoreID:removalID)
    }

    var category: PaperStatus? {
        let value = status.lowercased().replacingOccurrences(of:"^(article|manuscript|submission) ",with:"",options:.regularExpression)
        if value.hasPrefix("已录用") { return .accepted }
        if value.hasPrefix("已拒稿") { return .rejected }
        if value.hasPrefix("已撤稿") { return .withdrawn }
        if value.hasPrefix("withdrawn") { return .withdrawn }
        if value.hasPrefix("desk reject") { return .deskRejected }
        if value.hasPrefix("declined") || value.hasPrefix("not accepted") { return .rejected }
        if value.hasPrefix("reject") { return .rejected }
        if value.hasPrefix("in production") { return .accepted }
        if value.hasPrefix("accept") || value.hasPrefix("published") { return .accepted }
        if value.hasPrefix("draft") || value.hasPrefix("replaced") { return nil }
        return .pending
    }
}

struct IEEESnapshot: Codable {
    let date: Date
    var manuscripts: [IEEEManuscript]
}

// Preserve dashboard caches and cookie-only connections across upgrades.
@MainActor
final class PublisherStores: ObservableObject {
    let taylor=IEEEStore(portal:.taylor), wiley=IEEEStore(portal:.wiley), frontiers=IEEEStore(portal:.frontiers), bmj=IEEEStore(portal:.bmj)
    let scholarOne=IEEEStore(portal:.scholarOne)
    var stores:[IEEEStore] { [taylor,wiley,frontiers,bmj,scholarOne] }
    private var changes: AnyCancellable?
    init() {
        changes = Publishers.MergeMany(stores.map(\.objectWillChange)).sink { [weak self] in
            self?.objectWillChange.send()
        }
    }
    var papers:[IEEEManuscript] { stores.flatMap { $0.combined()?.manuscripts ?? [] } }
    var displayPapers:[IEEEManuscript] { stores.flatMap { $0.displaySnapshot?.manuscripts ?? [] } }
    var busy:Bool { stores.contains(where:\.refreshing) }
    func open(_ id:String) {
        guard let store=stores.first(where:{$0.login.portal.key==id}) else {return}
        if let deck=AccountDeck.current {deck.open(store.login.portal)} else {store.connect()}
    }

}

@MainActor
final class IEEEStore: NSObject, ObservableObject, SubmissionRemoving {
    static let dashboard = URL(string: "https://publishingportal.ieee.org/app/dashboard")!

    @Published private(set) var snapshot: IEEESnapshot?
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle {
        didSet { login.consoleFeedback(status) }
    }
    private var manualSignIn = false
    private var readCurrentDashboard = false
    private var selectedJournal: String?
    static let scholarJournals = [("bmj","The BMJ"),("bmjopen","BMJ Open"),
        ("bmjcasereports","BMJ Case Reports"),("heart","Heart"),("thorax","Thorax"),("gut","Gut")]
    nonisolated static func journalCode(_ input:String) -> String? {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard value.range(of:#"\A(?:https://mc\.manuscriptcentral\.com/)?[a-z0-9][a-z0-9_-]{0,63}/?\z"#,options:.regularExpression) != nil else {return nil}
        return value.split(separator:"/").last.map(String.init)
    }
    private var connectedSites:[String] {
        Set((snapshot?.manuscripts ?? []).compactMap{$0.scholarSite}.filter{Self.journalCode($0)==$0}).sorted()
    }
    private func openJournal() {
        guard !refreshing,login.canStartRequest() else {return}
        let known=Self.scholarJournals
        let sites=connectedSites
        let items=known+sites.filter{code in !known.contains{$0.0==code}}.map{($0,$0)}
        let picker=NSComboBox(frame:NSRect(x:0,y:0,width:385,height:28))
        picker.addItems(withObjectValues:items.map{$0.1})
        picker.placeholderString="期刊名称、代码或 mc.manuscriptcentral.com 期刊网址"
        picker.completes=true
        picker.numberOfVisibleItems=9
        picker.stringValue=items.first(where:{$0.0==(selectedJournal ?? sites.first)})?.1 ?? ""
        let prompt=NSAlert()
        prompt.messageText="ScholarOne · 选择期刊"
        prompt.informativeText="选择期刊或填写期刊网址。登录后进入 Author → Submitted Manuscripts，点「读取投稿」。仅同步当前页，刷新时复用官网会话。"
        prompt.addButton(withTitle:"打开期刊官网")
        prompt.addButton(withTitle:"取消")
        prompt.accessoryView=picker
        prompt.window.initialFirstResponder=picker
        while prompt.runModal() == .alertFirstButtonReturn {
            let value=picker.stringValue
            if let code=items.first(where:{$0.1.lowercased()==value.lowercased()})?.0 ?? Self.journalCode(value),
               let target=URL(string:"https://mc.manuscriptcentral.com/"+code){
                selectedJournal=code
                login.show(browser)
                navigation.load(target,in:browser)
                login.consoleFeedback(.idle)
                return
            }
            prompt.informativeText="请填入期刊代码或不含登录参数的官网地址，例如 https://mc.manuscriptcentral.com/bmjopen"
        }
    }
    static let springerDashboard = URL(string:"https://link.springernature.com/home/")!
    var isSpringer: Bool { login.portal == .springer }
    var active: Bool { snapshot != nil || login.enabled || login.dashboardConnected || login.accountID != nil || login.visible || connecting }
    // This control is independent of the session cookie and of the App password vault.
    var automaticRefresh:Bool {
        get { !UserDefaults.standard.bool(forKey:login.portal.key+".dashboardManualOnly") }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(!newValue,forKey:login.portal.key+".dashboardManualOnly")
        }
    }
    private var connecting = false
    private let cache: URL
    private let blocks: SubmissionBlocks
    let alerts: SubmissionAlertHistory
    let login: PortalLogin
    private static func cacheURL(_ portal: Portal) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PaperDeck/" + portal.key + ".json")
    }
    private lazy var browser: WKWebView = {
        let view = login.makeBrowser()
        view.navigationDelegate = navigation
        return view
    }()
    private let navigation = SubmissionNavigation()
    private var task: Task<Void, Never>?

    init(portal: Portal = .ieee, cache: URL? = nil, defaults: UserDefaults = .standard, accountID:UUID?=nil) {
        precondition(portal != .openReview && portal != .cmt)
        login = PortalLogin(portal, defaults: defaults, accountID:accountID)
        blocks = SubmissionBlocks(defaults)
        alerts = SubmissionAlertHistory(defaults)
        self.cache = cache ?? Self.cacheURL(portal)
        snapshot = (try? Data(contentsOf: self.cache)).flatMap { try? JSONDecoder().decode(IEEESnapshot.self, from: $0) }
        super.init()
        if let rows = snapshot?.manuscripts { snapshot?.manuscripts = blocks.keeping(rows) }
        reassignAuthors()
        if login.limited { status = .failed(login.limitMessage) }
        login.onRetryReady = { [weak self] in
            guard let self, !self.refreshing else { return }
            self.status = .retryReady
        }
        navigation.onLimit = { [weak self] retry in self?.login.limit(retry) }
        navigation.allowedMainURL = { [weak self] url in
            guard let self else { return false }
            if portal.isORCIDRoute(url) {
                guard self.login.visible else { return false }
                self.manualSignIn = true
                self.login.consoleFeedback(.partial("请在 ORCID 官网完成登录与授权，再返回投稿列表"))
                return true
            }
            return portal.permits(url)
        }
        navigation.interactiveSignIn = { [weak login] url in
            login?.visible == true && portal.isORCIDRoute(url)
        }
        if portal == .scholarOne {
            login.conferenceList={ [weak self] in self?.openJournal() }
            login.readConsole={ [weak self] in
                guard let self,!self.refreshing,self.login.visible,self.login.canStartRequest() else {return}
                self.readCurrentDashboard=true
                self.refresh()
            }
        }
        if let dashboard=portal.authorDashboard {
            navigation.onFinish = { [weak self] url in
                guard let self, self.manualSignIn, self.login.visible, !self.refreshing,
                      portal.isDashboard(url) else { return }
                self.login.readConsole?()
            }
            login.conferenceList = { [weak self] in
                guard let self, !self.refreshing, self.login.canStartRequest() else { return }
                // Start from the publisher, never replay a previous POST or OAuth URL.
                self.manualSignIn = true
                self.navigation.load(portal == .bmj ? Portal.bmjHome : dashboard, in:self.browser)
                self.login.consoleFeedback(.idle)
            }
            login.readConsole = { [weak self] in
                guard let self, !self.refreshing, let url=self.browser.url, !self.browser.isLoading,
                      self.navigation.failure == nil, self.login.canStartRequest() else { return }
                guard portal.isDashboard(url) else {
                    self.login.consoleFeedback(.failed(portal == .bmj ? "请先查询稿号或用 ORCID 登录，看到结果后再读取" : "请先完成官网登录，返回作者投稿列表后再读取"))
                    return
                }
                self.readCurrentDashboard = true
                self.manualSignIn = true
                self.refresh()
            }
        }
    }


    func resetLogin(refreshAfter:Bool) {
        guard !refreshing else { return }
        clock.started()
        refreshing = true
        status = .running("正在清理旧会话…")
        Task {
            await login.clear([browser])
            connecting = false
            if snapshot != nil {
                    do {
                        let archive=cache.deletingLastPathComponent().appendingPathComponent((login.portal.key+"-")+UUID().uuidString+".json")
                        try FileManager.default.moveItem(at:cache,to:archive)
                        snapshot=nil
                    }
                    catch { refreshing=false; status = .failed("请检查原账号缓存"); return }
            }
            browser = login.makeBrowser()
            browser.navigationDelegate = navigation
            refreshing = false
            status = login.limited ? .failed(login.limitMessage) : .idle
            if refreshAfter { refresh() }
        }
    }

    func connect() {
        guard login.canStartRequest() else { status = .failed(login.limitMessage); return }
        if login.portal == .scholarOne {openJournal();return}
        // The user chose ↗ after a silent login failed. Keep any verification
        // page intact and don't start a second login just to show the form.
        if !refreshing, case .failed = status, navigation.failure == nil,
           let page=browser.url, login.portal != .ieee,
           login.portal.passwordPage(page) || login.needsAttention {
            manualSignIn = login.portal.usesAuthorDashboard
            login.show(browser)
            login.consoleFeedback(status)
            return
        }
        if login.portal == .bmj {
            guard !refreshing else {return}
            manualSignIn=true
            login.show(browser)
            navigation.load(Portal.bmjHome,in:browser)
            login.consoleFeedback(.partial("输入稿号查询单篇，或用 ORCID 登录查看投稿历史。显示结果后点「读取投稿」。"))
            return
        }
        connecting=true
        if login.portal.usesAuthorDashboard {
            if !refreshing { refresh() }
            login.show(browser)
            return
        }
        if isSpringer {
            if !refreshing && (login.canSignIn || browser.url == nil || navigation.failure != nil || isResearchPage(browser.url)) {
                refresh()
            }
            login.show(browser)
            return
        }
        // A failed background attempt may already have a challenge or an
        // error on screen. Reveal that page without submitting the form again.
        if !refreshing, case .failed = status, navigation.failure == nil,
           let current=browser.url, isLoginPage(current) || current == Self.dashboard {
            login.show(browser)
            return
        }
        if !refreshing { login.retryLegacyIEEE() }
        if login.canSignIn {
            // Opening the official window must use the same single sign-in
            // attempt as a background refresh, even if the form is visible.
            if !refreshing { refresh() }
            login.show(browser)
            return
        }
        if !refreshing && (browser.url == nil || navigation.failure != nil ||
            browser.url?.host == Self.dashboard.host && browser.url?.path != Self.dashboard.path) {
            navigation.load(Self.dashboard, in:browser)
        }
        login.show(browser)
    }

    private(set) var clock=SubmissionClock()
    func refresh(quiet:Bool=false, retrying:Bool=false) {
        guard (login.portal == .ieee || active), !refreshing else { return }
        if login.portal == .scholarOne && !readCurrentDashboard && (login.visible || connectedSites.isEmpty) {return}
        guard login.canStartRequest() else { login.finish(); status = .failed(login.limitMessage); return }
        login.startRefresh(retrying:retrying)
        clock.started()
        refreshing = true
        status = .running("正在连接 " + login.portal.rawValue + "…")
        task = Task {
            defer {
                refreshing = false
                if login.portal.usesAuthorDashboard {
                    connecting = false
                    readCurrentDashboard = false
                }
                task = nil
                login.finishRefresh(status, notBefore:navigation.failure?.retryAfter)
            }
            do {
                if login.portal == .scholarOne {
                    try await refreshScholarOne()
                    return
                }
                if login.portal == .bmj {
                    try await refreshBMJ()
                    return
                }
                if login.portal.usesAuthorDashboard {
                    try await refreshDashboard(quiet:quiet)
                    return
                }
                if isSpringer {
                    try await refreshSpringer()
                    return
                }
                guard let scriptURL = Bundle.main.url(forResource: "IEEEPublishing", withExtension: "js") else {
                    throw SubmissionReadError("找不到 IEEE 投稿读取脚本")
                }
                let script = try String(contentsOf: scriptURL, encoding: .utf8)
                var rows: [IEEEManuscript]
                do {
                    login.begin()
                    status = .running("正在复用 IEEE 独立浏览器会话…")
                    if login.visible, let current = browser.url, current.host != Self.dashboard.host, navigation.failure == nil {
                        guard login.canSignIn, login.portal.passwordPage(current) else {
                            throw SubmissionReadError("请先在 IEEE 窗口完成验证，再刷新")
                        }
                        // Reuse the open form. Do not reload over manual edits.
                    } else {
                        navigation.load(Self.dashboard, in: browser)
                    }
                    rows = try await readPage(Self.dashboard, script: script, in: browser, navigation: navigation,
                                              seconds: 90, timeoutMessage: "未读到 Publishing Portal 作者列表，已保留本机记录，请点 ↗ 查看")
                }
                let merged = blocks.keeping(try Self.mergedPublishingRows(rows, previous:snapshot?.manuscripts ?? []))
                try Task.checkCancellation()
                try save(IEEESnapshot(date:Date(),manuscripts:merged))
                UserDefaults.standard.removeObject(forKey:"IEEE.lastReadError")
                login.signedIn()
                status = Self.refreshOutcome(merged, automatic: login.attempted)
            } catch {
                if login.portal == .ieee && CommandLine.arguments.contains("--refresh-ieee") {
                    // No URLs, submission data or identifiers in diagnostics.
                    let reason=error.localizedDescription
                    let result = reason.contains("解锁") ? "locked-or-unavailable" :
                        reason.contains("跳转站点") ? "redirect" :
                        reason.contains("作者列表") ? "list" :
                        reason.contains("验证") ? "verification" :
                        reason.contains("核对账号") ? "mismatch" : "connection"
                    UserDefaults.standard.set(result,forKey:"IEEE.lastReadError")
                }
                if login.limited { status = .failed(login.limitMessage); return }
                status = (Task.isCancelled || error is CancellationError) ? .cancelled : .failed(error.localizedDescription)
            }
        }
    }

    private func isResearchPage(_ url: URL?) -> Bool {
        guard let url, Portal.springer.permits(url) else { return false }
        return url.host == "link.springernature.com" && url.path == "/home" ||
            url.host == "my-profile.springernature.com" && ["","/","/home","/research","/your-research"].contains(url.path)
    }

    nonisolated static func springerRows(_ json:String, previous:[IEEEManuscript]) throws -> [IEEEManuscript] {
        try publisherRows(json, portal:.springer, previous:previous)
    }

    nonisolated static func publisherRows(_ json:String, portal:Portal, previous:[IEEEManuscript]) throws -> [IEEEManuscript] {
        guard portal == .springer || portal.usesAuthorDashboard else { throw SubmissionReadError("平台不匹配") }
        var rows = try JSONDecoder().decode([IEEEManuscript].self, from:Data(json.utf8))
        if portal == .scholarOne {
            guard let site=rows.first?.scholarSite, journalCode(site)==site,rows.count<=5000 else {throw SubmissionReadError("请核对期刊")}
            var known=Dictionary(previous.map{($0.attemptID,$0)},uniquingKeysWith:{a,_ in a})
            var seen=Set<String>()
            for var p in rows {
                p.publisher=portal.rawValue
                p.springer=nil
                p.originalNumber=nil
                p.retained=nil
                guard p.scholarSite==site,!p.title.isEmpty,!p.status.isEmpty,!p.publication.isEmpty,p.overview==nil,
                      p.number.range(of:#"\A(?=.*\d)[A-Za-z0-9][A-Za-z0-9._/-]{0,79}\z"#,options:.regularExpression) != nil,
                      seen.insert(p.attemptID).inserted else {throw SubmissionReadError("请核对 ScholarOne 稿件")}
                if let old=known[p.attemptID] {
                    if (Int(old.revision?.dropFirst() ?? "") ?? 0) > (Int(p.revision?.dropFirst() ?? "") ?? 0) {continue}
                    p.submittedAt=p.submittedAt ?? old.submittedAt
                    p.byline=old.byline
                    p.authorRoles=old.authorRoles
                }
                known[p.attemptID]=p
            }
            return known.values.sorted{
                if $0.submittedAt == $1.submittedAt {return $0.attemptID<$1.attemptID}
                return ($0.submittedAt ?? 0)>($1.submittedAt ?? 0)
            }
        }
        let singleBMJRead = portal == .bmj && rows.count == 1 && rows[0].bmjDirect == true
        var ids=Set<String>()
        for i in rows.indices {
            rows[i].springer = portal == .springer ? true : nil
            rows[i].publisher = portal.usesAuthorDashboard ? portal.rawValue : nil
            rows[i].originalNumber = nil
            rows[i].retained = nil
            let paper=rows[i]
            guard !paper.title.isEmpty, !paper.publication.isEmpty, !paper.number.isEmpty,
                  !paper.status.isEmpty, paper.overview == nil, ids.insert(paper.attemptID).inserted
            else { throw SubmissionReadError(portal.rawValue + " 列表不完整，已保留原记录") }
            if portal == .bmj {
                guard Portal.bmjArticle(paper.number) != nil else {throw SubmissionReadError("请核对 BMJ 稿号")}
                if let old=previous.first(where:{$0.attemptID==paper.attemptID}) {
                    // A lookup of a known article must not disconnect the ORCID history.
                    if old.bmjDirect != true {rows[i].bmjDirect=nil}
                    if paper.title == paper.number {rows[i].title=old.title}
                    if paper.publication=="BMJ" {rows[i].publication=old.publication}
                    rows[i].submittedAt=paper.submittedAt ?? old.submittedAt
                }
                continue
            }
            let sameJournal=previous.filter { $0.source==paper.source && $0.publication==paper.publication }
            let exact=sameJournal.first { $0.number==paper.number }
            let aliases=sameJournal.filter { $0.title==paper.title &&
                ($0.number.hasPrefix("pending:") || (portal.usesAuthorDashboard && paper.number.hasPrefix("pending:"))) }
            if let old=exact ?? (aliases.count==1 ? aliases.first:nil) {
                if paper.number.hasPrefix("pending:") { rows[i].number=old.number }
                rows[i].originalNumber=old.originalNumber ?? old.number
                rows[i].submittedAt=paper.submittedAt ?? old.submittedAt
            }
        }
        guard Set(rows.map(\.attemptID)).count == rows.count else { throw SubmissionReadError("请核对 " + portal.rawValue + " 重复稿件") }
        if portal != .bmj && !previous.isEmpty && Set(rows.map(\.attemptID)).isDisjoint(with:previous.map(\.attemptID)) {
            throw SubmissionReadError(portal.rawValue + " 未返回原有稿件，请核对账号，原记录已保留")
        }
        if portal.usesAuthorDashboard {
            let current=Set(rows.map(\.attemptID))
            for var prior in previous where prior.source==portal.rawValue && !current.contains(prior.attemptID) {
                if !singleBMJRead {prior.retained=true}
                rows.append(prior)
            }
        }
        return rows.sorted { ($0.submittedAt ?? 0) > ($1.submittedAt ?? 0) }
    }

    // Read only a page opened by the author or a previously confirmed article.
    // A partial run never replaces the last good snapshot or sends alerts.
    private func refreshScholarOne() async throws {
        let manual=readCurrentDashboard
        let sites=manual ? [selectedJournal].compactMap{$0} : connectedSites
        guard !sites.isEmpty,manual == login.visible else {throw SubmissionReadError("请选择期刊，在作者列表点「读取投稿」")}
        guard let file=Bundle.main.url(forResource:"PublisherPortal",withExtension:"js") else {throw SubmissionReadError("找不到投稿读取脚本")}
        let script="return "+(try String(contentsOf:file,encoding:.utf8))
        var missed=[String](),count=0
        login.begin()
        for site in sites {
            try Task.checkCancellation()
            try login.checkLimit()
            guard manual == login.visible else {throw CancellationError()}
            if !manual {navigation.load(URL(string:"https://mc.manuscriptcentral.com/"+site)!,in:browser)}
            let job=manual ? "" : UUID().uuidString
            let limit=ProcessInfo.processInfo.systemUptime+(manual ? 5:25)
            var done=false
            while ProcessInfo.processInfo.systemUptime<limit {
                try await Task.sleep(nanoseconds:400_000_000)
                try login.checkLimit()
                if manual != login.visible {throw CancellationError()}
                if navigation.failure != nil {break}
                guard !browser.isLoading,let page=browser.url else {continue}
                guard login.portal.permits(page),page.path.trimmingCharacters(in:CharacterSet(charactersIn:"/")).lowercased()==site else {break}
                let result=try? await browser.callAsyncJavaScript(script,arguments:["scholarOneSite":site,"scholarOneRun":job],in:nil,contentWorld:.defaultClient)
                guard browser.url==page,!browser.isLoading,let value=result as? String else {continue}
                if value=="rate-limited" {login.limit();throw SubmissionReadError(login.limitMessage)}
                if value.isEmpty {continue}
                guard value.hasPrefix("["),let pageRows=try? JSONDecoder().decode([IEEEManuscript].self,from:Data(value.utf8)),
                      pageRows.first?.scholarSite==site else {break}
                let old=snapshot?.manuscripts ?? []
                let rows=blocks.keeping(try Self.publisherRows(value,portal:.scholarOne,previous:old),replacing:old)
                try Task.checkCancellation()
                guard manual == login.visible else {throw CancellationError()}
                try save(IEEESnapshot(date:Date(),manuscripts:rows),notify:old.contains{$0.scholarSite==site})
                count+=pageRows.count
                done=true
                break
            }
            if !done {
                let name = Self.scholarJournals.first(where:{$0.0==site})?.1 ?? site
                let reason = navigation.failure?.message ?? "请登录后进入 Author → Submitted Manuscripts 读取"
                missed.append(name + " · " + reason)
                if let after = navigation.failure?.retryAfter, after > Date() { break }
            }
        }
        if count>0 {login.signedIn()}
        let detail=missed.joined(separator:"；")+"，已保留原记录"
        status=missed.isEmpty ? .succeeded("已读取 \(count) 篇") : count>0 ? .partial(detail) : .failed(detail)
    }

    private func refreshBMJ() async throws {
        let previous=snapshot?.manuscripts ?? []
        let portal=Portal.bmj
        guard let home=portal.authorDashboard, let file=Bundle.main.url(forResource:"PublisherPortal",withExtension:"js")
        else {throw SubmissionReadError("找不到 BMJ 读取脚本")}
        let script=try String(contentsOf:file,encoding:.utf8)
        login.begin()
        let interactive=readCurrentDashboard
        var targets=[URL]()
        if interactive {
            guard let page=browser.url,portal.isDashboard(page) else {throw SubmissionReadError("请先查询稿号或登录 ORCID")}
            targets=[page]
        } else {
            guard !login.visible else {throw SubmissionReadError("请在 BMJ 结果页点「读取投稿」")}
            if previous.isEmpty || previous.contains(where:{$0.bmjDirect != true}) {targets.append(home)}
            targets += previous.filter{$0.bmjDirect==true}.compactMap{Portal.bmjArticle($0.number)}
            guard !targets.isEmpty else {throw SubmissionReadError("请从 BMJ 官网添加投稿")}
        }
        var collected=[IEEEManuscript]()
        for target in targets {
            try Task.checkCancellation()
            guard login.canStartRequest() else {throw SubmissionReadError(login.limitMessage)}
            if target != home && collected.contains(where:{$0.number.lowercased()==target.lastPathComponent.lowercased()}) {continue}
            if !interactive {navigation.load(target,in:browser)}
            let deadline=ProcessInfo.processInfo.systemUptime+50
            let job=UUID().uuidString
            var last="",done=false
            while ProcessInfo.processInfo.systemUptime<deadline {
                try await Task.sleep(nanoseconds:500_000_000)
                try login.checkLimit()
                if let failure=navigation.failure {throw failure}
                if interactive && !login.visible {throw CancellationError()}
                if !interactive && login.visible {throw CancellationError()}
                guard !browser.isLoading,let page=browser.url else {continue}
                guard portal.isDashboard(page),page.path==target.path else {break}
                let value=try await browser.callAsyncJavaScript("return "+script,arguments:["bmjJob":job],in:nil,contentWorld:.defaultClient) as? String
                guard browser.url==page,let value,!value.isEmpty else {last="";continue}
                if value=="rate-limited" {login.limit();throw SubmissionReadError(login.limitMessage)}
                if value=="signin" {break}
                if value != last {last=value;continue}
                if value=="incomplete" {throw SubmissionReadError("BMJ 列表不完整，请清除筛选并从首页读取。已保留原记录")}
                let batch=try JSONDecoder().decode([IEEEManuscript].self,from:Data(value.utf8))
                guard !batch.isEmpty, target.path==home.path || (batch.count==1 && batch[0].number.lowercased()==target.lastPathComponent.lowercased())
                else {break}
                collected += batch
                done=true
                break
            }
            if !done {throw SubmissionReadError("请打开 BMJ 核对稿号或完成 ORCID 登录，已保留原记录")}
        }
        let raw=String(decoding:try JSONEncoder().encode(collected),as:UTF8.self)
        let rows=blocks.keeping(try Self.publisherRows(raw,portal:portal,previous:previous),replacing:previous)
        try Task.checkCancellation()
        try save(IEEESnapshot(date:Date(),manuscripts:rows))
        login.signedIn()
        status=Self.refreshOutcome(rows,automatic:false)
    }

    private func refreshDashboard(quiet:Bool) async throws {
        let portal=login.portal
        guard let url=portal.authorDashboard, let file=Bundle.main.url(forResource:"PublisherPortal",withExtension:"js")
        else { throw SubmissionReadError("找不到投稿读取脚本") }
        let script=try String(contentsOf:file,encoding:.utf8)
        let manual=SubmissionReadError(portal.rawValue+" 需要登录，请点 ↗ 完成后刷新")
        login.begin()
        // Don't navigate away from an in-progress sign-in or challenge.
        if !readCurrentDashboard && !(login.visible && browser.url != nil && browser.url.map({ !portal.isDashboard($0) }) == true && navigation.failure == nil) {
            manualSignIn = false
            navigation.load(url,in:browser)
        }
        let start=ProcessInfo.processInfo.systemUptime
        let end=start + (quiet && !login.enabled ? 40 : 120)
        var last=""
        var showedLogin = login.visible
        var loadingSince: TimeInterval?
        while ProcessInfo.processInfo.systemUptime < end {
            try await Task.sleep(nanoseconds:500_000_000)
            try login.checkLimit()
            if let error=navigation.failure { throw error }
            if (showedLogin || connecting) && !login.visible { throw CancellationError() }
            if browser.isLoading || browser.url == nil {
                let now = ProcessInfo.processInfo.systemUptime
                if loadingSince == nil { loadingSince=now }
                if now-(loadingSince ?? now) > 20 {
                    throw SubmissionReadError(portal.rawValue + " 加载较慢，请等待网页或点「重新打开」")
                }
                continue
            }
            loadingSince=nil
            guard let page=browser.url else { continue }
            if portal.isORCIDRoute(page) {
                manualSignIn = true
                status = .partial("请在 ORCID 官网完成登录与授权，返回列表后可点「读取投稿」")
                return
            }
            guard portal.permits(page) else { throw manual }
            if !portal.isDashboard(page) {
                last=""
                if !manualSignIn && ((login.enabled && !login.paused) || login.attempted) {
                    do {
                        try await login.advance(browser)
                        if login.attempted {status = .running("正在自动登录…")}
                        continue
                    } catch {
                        // Keep the actual form intact. Do not loop on the same challenge.
                        if login.visible { manualSignIn = true }
                        throw error
                    }
                }
                // Allow broker redirects to finish, but never surface a window
                // from a refresh when manual authentication is needed.
                if !login.visible {
                    if !portal.passwordPage(page) && ProcessInfo.processInfo.systemUptime-start < 10 { continue }
                    login.setDashboardConnected(false)
                    throw manual
                }
                showedLogin = true
                manualSignIn = true
                if portal.passwordPage(page) {
                    status = .partial("请在官网登录（可选 ORCID），返回列表后可点「读取投稿」")
                    return
                }
                status = .running("正在前往官网登录页…")
                continue
            }
            let result=try? await browser.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
            guard browser.url==page, !browser.isLoading, let result, !result.isEmpty else {last="";continue}
            if result=="rate-limited" { login.limit(); throw SubmissionReadError(login.limitMessage) }
            // Wait for two identical reads before trusting a dynamically rendered list.
            guard last==result else { last=result;continue }
            if result=="incomplete" { throw SubmissionReadError("列表有筛选、分页或缺失字段，已保留原记录") }
            let previous = snapshot?.manuscripts ?? []
            let rows = blocks.keeping(try Self.publisherRows(result,portal:portal,previous:previous), replacing: previous)
            try Task.checkCancellation()
            try save(IEEESnapshot(date:Date(),manuscripts:rows))
            login.signedIn()
            status = Self.refreshOutcome(rows, automatic: login.attempted)
            return
        }
        throw manual
    }

    private func refreshSpringer() async throws {
        guard let file=Bundle.main.url(forResource:"SpringerPortal",withExtension:"js") else {
            throw SubmissionReadError("找不到 Springer Nature 读取脚本")
        }
        let script=try String(contentsOf:file,encoding:.utf8)
        login.begin()
        if login.visible, let url=browser.url, !isResearchPage(url), navigation.failure == nil {
            guard login.canSignIn, login.portal.passwordPage(url) else {
                throw SubmissionReadError("请先在 Springer Nature 窗口完成登录")
            }
        } else {
            navigation.load(Self.springerDashboard,in:browser)
        }
        let end=ProcessInfo.processInfo.systemUptime+80
        while ProcessInfo.processInfo.systemUptime < end {
            try await Task.sleep(nanoseconds:500_000_000)
            try login.checkLimit()
            if let error=navigation.failure {
                if (error.retryAfter ?? .distantPast) <= Date(), let profile=login.springerFallback(for:navigation.unavailableURL) {
                    status = .running("正在通过 Springer Nature 个人主页连接…")
                    navigation.load(profile,in:browser)
                    continue
                }
                throw error
            }
            guard !browser.isLoading, let page=browser.url, login.portal.permits(page) else {continue}
            if !isResearchPage(page) {
                try await login.advance(browser)
                continue
            }
            let result=try? await browser.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
            guard browser.url==page, !browser.isLoading, let result, !result.isEmpty else {continue}
            if result=="rate-limited" { login.limit(); throw SubmissionReadError(login.limitMessage) }
            if result=="incomplete" { throw SubmissionReadError("投稿列表未完整加载，已保留原记录") }
            let previous = snapshot?.manuscripts ?? []
            let rows = blocks.keeping(try Self.springerRows(result,previous:previous), replacing: previous)
            try save(IEEESnapshot(date:Date(),manuscripts:rows))
            login.signedIn()
            status = .succeeded(login.attempted ? "自动登录成功" : "已复用登录")
            return
        }
        throw SubmissionReadError("未读到 Springer Nature 投稿，请点 ↗ 查看 Submitted")
    }

    func reassignAuthors() {
        guard var updated = snapshot else { return }
        for i in updated.manuscripts.indices { updated.manuscripts[i].reassign() }
        snapshot = updated
    }

    // Keep the authentication result separate from local totals. Selection,
    // profile merging and deletion can all change those without a new login.
    static func refreshOutcome(_ rows: [IEEEManuscript], automatic: Bool) -> SubmissionRefreshStatus {
        let kept = rows.filter { $0.retained == true }.count
        if kept > 0 { return .partial("本机 \(rows.count) 条 · 其中 \(kept) 条待核对") }
        return .succeeded(automatic ? "自动登录" : "已复用登录")
    }

    func removeSubmissions(_ ids: Set<String>, mode: SubmissionRemoval) throws -> Set<String> {
        guard var next = snapshot else { return [] }
        let removed = next.manuscripts.filter { ids.contains($0.attemptID) }
        guard !removed.isEmpty else { return [] }
        guard !refreshing else { throw SubmissionReadError(login.portal.rawValue + " 正在刷新，请稍后重试。") }
        next.manuscripts.removeAll { ids.contains($0.attemptID) }
        try save(next, notify: false)
        if login.portal == .scholarOne && next.manuscripts.isEmpty {
            login.setDashboardConnected(false)
            status = .idle
        }
        if mode == .permanent { blocks.block(Set(removed.map(\.removalID))) }
        if case .partial = status {
            // A local deletion is not a successful network refresh.
            let kept = next.manuscripts.filter { $0.retained == true }.count
            status = .partial(kept > 0 ? "本机 \(next.manuscripts.count) 条 · 其中 \(kept) 条待核对" : "上次官网未返回全部记录")
        }
        return Set(removed.map(\.attemptID))
    }

    private func save(_ latest: IEEESnapshot, notify: Bool = true) throws {
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(latest).write(to: cache, options: .atomic)
        } catch {
            throw SubmissionReadError("写入本机投稿记录失败 · " + error.localizedDescription)
        }
        let previous = snapshot
        snapshot = latest
        alerts.report(login.portal.rawValue, before:previous?.manuscripts.map(\.alertRow) ?? [],
                      after:latest.manuscripts.map(\.alertRow), hasBaseline:previous != nil, notify:notify)
    }

    // A dashboard omission cannot establish a withdrawal or a rejection.
    nonisolated static func mergedPublishingRows(_ current:[IEEEManuscript], previous:[IEEEManuscript]) throws -> [IEEEManuscript] {
        func key(_ id:String) -> String { id.trimmingCharacters(in:.whitespacesAndNewlines).uppercased() }
        guard !current.isEmpty else { throw SubmissionReadError("IEEE 未返回稿件，已保留原记录") }
        let prior=Dictionary(grouping:previous,by:{key($0.number)})
        var seen=Set<String>()
        var result=[IEEEManuscript]()
        for var row in current {
            let id=key(row.number)
            guard !id.isEmpty, !row.title.isEmpty, !row.status.isEmpty, row.springer != true, row.publisher == nil,
                  seen.insert(id).inserted else { throw SubmissionReadError("IEEE 稿号不完整或重复，已保留原记录") }
            if let old=prior[id]?.first {
                row.originalNumber=old.originalNumber ?? (row.number==old.number ? nil : old.number)
                row.submittedAt=row.submittedAt ?? old.submittedAt
                if row.publication.isEmpty { row.publication=old.publication }
                if row.byline == nil {
                    row.byline=old.byline
                    row.authorRoles=old.authorRoles
                    row.correspondingFromRule=old.correspondingFromRule
                }
            }
            row.retained=nil
            row.reassign()
            result.append(row)
        }
        if !previous.isEmpty && seen.isDisjoint(with:prior.keys) {
            throw SubmissionReadError("IEEE 未匹配原稿号，请核对账号，已保留原记录")
        }
        for var old in previous where !seen.contains(key(old.number)) {
            old.retained=true
            result.append(old)
        }
        guard Set(result.map(\.attemptID)).count == result.count else {throw SubmissionReadError("IEEE 稿号冲突，已保留原记录")}
        return result.sorted { ($0.submittedAt ?? 0) > ($1.submittedAt ?? 0) }
    }

    private func isLoginPage(_ url: URL) -> Bool {
        if isSpringer { return url.host=="idp.springernature.com" }
        return url.host == "services10.ieee.org" ||
            ((url.host == "www.ieee.org" || url.host == "ieee.org") && url.path.hasPrefix("/profile/"))
    }


    private func readPage<T: Decodable>(_ url: URL, script: String, in browser: WKWebView,
                                        navigation: SubmissionNavigation, seconds: Int,
                                        timeoutMessage: String) async throws -> T {
        var deadline = ProcessInfo.processInfo.systemUptime + Double(seconds)
        let readingDashboard = url == Self.dashboard
        var enteredLogin = false
        var waitingForResult = false
        var returnedFromLogin = false
        var openedLogin = false
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            try login.checkLimit()
            if let failure = navigation.failure { throw failure }
            if let current = browser.url, current.scheme == "https" {
                if readingDashboard, !enteredLogin, isLoginPage(current) {
                    enteredLogin = true
                    deadline = max(deadline, ProcessInfo.processInfo.systemUptime + 65)
                    status = .running("正在跳转 IEEE 登录…")
                }
                if browser.isLoading {
                    try await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                if isLoginPage(current) {
                    guard readingDashboard else { throw SubmissionReadError("IEEE 作者页需要验证") }
                    if login.visible && !login.canSignIn && !login.attempted { throw SubmissionReadError("请在 IEEE 窗口完成验证，再刷新") }
                    try await login.advance(browser)
                    if login.attempted && !waitingForResult {
                        waitingForResult = true
                        deadline = max(deadline, ProcessInfo.processInfo.systemUptime + 75)
                        status = .running("正在等待 IEEE 验证自动登录…")
                    }
                } else if current.host == Self.dashboard.host, login.portal.permits(current) {
                    if current.path == "/app/home" && !openedLogin && !login.attempted {
                        let signIn = "return !!document.querySelector('a[href=\"/app/login\"]')"
                        if (try? await browser.callAsyncJavaScript(signIn,arguments:[:],in:nil,contentWorld:.defaultClient)) as? Bool == true, browser.url==current {
                            openedLogin=true
                            navigation.load(URL(string:"https://publishingportal.ieee.org/app/login")!,in:browser)
                        }
                    }
                    guard current.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))=="app/dashboard" else {
                        try await Task.sleep(nanoseconds:400_000_000)
                        continue
                    }
                    if readingDashboard, enteredLogin, !returnedFromLogin {
                        returnedFromLogin = true
                        deadline = ProcessInfo.processInfo.systemUptime + 45
                        status = .running("已返回 IEEE 投稿后台，正在读取列表…")
                    }
                    if let json = try? await browser.callAsyncJavaScript("return " + script, arguments: [:], in: nil, contentWorld: .defaultClient) as? String, !json.isEmpty, browser.url==current, !browser.isLoading {
                        if json == "rate-limited" {
                            login.limit()
                            throw SubmissionReadError(login.limitMessage)
                        }
                        if json=="incomplete" { throw SubmissionReadError("IEEE 作者列表加载不完整，已保留原记录") }
                        if json=="loading-pages" {
                            status = .running("正在汇总 IEEE 作者投稿…")
                            try await Task.sleep(nanoseconds:500_000_000)
                            continue
                        }
                        do {
                            return try JSONDecoder().decode(T.self, from: Data(json.utf8))
                        } catch {
                            throw SubmissionReadError("IEEE 投稿页面返回了无法识别的数据")
                        }
                    }
                }
            }
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        if let current = browser.url, isLoginPage(current) || current.host=="usermanagement.chronoshub.tech" || current.path=="/app/login" {
            throw SubmissionReadError("IEEE 登录超时，请点 ↗ 查看官网提示")
        }
        throw SubmissionReadError(timeoutMessage)
    }
}
