import AppKit
import SwiftUI
import WebKit

struct IEEEManuscript: Codable, TrackedSubmission {
    var byline: AuthorByline? = nil
    let number, title, status, publication: String
    let overview: URL?
    var authorRoles: [AuthorRole]? = nil
    var correspondingFromRule: Bool? = nil
    var submittedAt: Double? = nil  // Unix seconds, when supplied by the portal

    var springer: Bool? = nil
    var source: String { springer == true ? "Springer Nature" : "IEEE" }
    var originalNumber: String? = nil
    var displayNumber: String { number.hasPrefix("pending:") ? "待分配稿号" : number }
    var boardID: String? {
        guard let overview, overview.host == "ieee.submission.researchexchange.com",
              overview.path.hasPrefix("/submission/submissionBoard/"),
              overview.pathComponents.count >= 4 else { return nil }
        return overview.pathComponents[3]
    }

    var category: PaperStatus? {
        let value = status.lowercased()
        if value.hasPrefix("withdrawn") { return .withdrawn }
        if value.hasPrefix("desk reject") { return .deskRejected }
        if springer == true && (value.hasPrefix("declined") || value.hasPrefix("not accepted")) { return .rejected }
        if value.hasPrefix("reject") { return .rejected }
        if springer == true && value.hasPrefix("in production") { return .accepted }
        if value.hasPrefix("accept") || value.hasPrefix("published") { return .accepted }
        if value.hasPrefix("draft") || value.hasPrefix("replaced") { return nil }
        return .pending
    }
}

private struct IEEEAuthor: Decodable {
    let name: String
    let corresponding: Bool
}

struct IEEESnapshot: Codable {
    let date: Date
    var manuscripts: [IEEEManuscript]
}

@MainActor
final class IEEEStore: NSObject, ObservableObject {
    static let dashboard = URL(string: "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all")!

    @Published private(set) var snapshot: IEEESnapshot?
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle
    static let springerDashboard = URL(string:"https://link.springernature.com/home/")!
    var isSpringer: Bool { login.portal == .springer }
    var active: Bool { snapshot != nil || login.enabled || login.visible || connecting }
    private var connecting = false
    private let cache: URL
    let login: PortalLogin
    private static func cacheURL(_ portal: Portal) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(portal == .springer ? "PaperDeck/springer.json" : "PaperDeck/ieee.json")
    }
    private lazy var browser = login.makeBrowser()
    private let navigation = SubmissionNavigation()
    // Keep the dashboard available while reading individual author lists.
    private lazy var authorBrowser = login.makeBrowser()
    private let authorNavigation = SubmissionNavigation()
    private var task: Task<Void, Never>?

    init(portal: Portal = .ieee) {
        precondition(portal == .springer || portal == .ieee)
        login = PortalLogin(portal)
        cache = Self.cacheURL(portal)
        snapshot = (try? Data(contentsOf: cache)).flatMap { try? JSONDecoder().decode(IEEESnapshot.self, from: $0) }
        super.init()
        reassignAuthors()
        if login.limited { status = .failed(login.limitMessage) }
        login.onRetryReady = { [weak self] in
            guard let self, !self.refreshing else { return }
            self.status = .retryReady
        }
        navigation.onLimit = { [weak self] retry in self?.login.limit(retry) }
        authorNavigation.onLimit = navigation.onLimit
        navigation.allowedMainURL = portal.permits
        authorNavigation.allowedMainURL = portal.permits
        browser.navigationDelegate = navigation
        if !isSpringer { authorBrowser.navigationDelegate = authorNavigation }
    }


    func resetLogin(refreshAfter:Bool) {
        guard !refreshing else { return }
        clock.started()
        refreshing = true
        status = .running("正在清理旧会话…")
        Task {
            await login.clear(isSpringer ? [browser] : [browser,authorBrowser])
            connecting = false
            if isSpringer {
                if snapshot != nil {
                    do {
                        let archive=cache.deletingLastPathComponent().appendingPathComponent("springer-"+UUID().uuidString+".json")
                        try FileManager.default.moveItem(at:cache,to:archive)
                        snapshot=nil
                    }
                    catch { refreshing=false; status = .failed("请检查原账号缓存"); return }
                }
            }
            browser = login.makeBrowser()
            browser.navigationDelegate = navigation
            if !isSpringer { authorBrowser = login.makeBrowser() }
            if !isSpringer { authorBrowser.navigationDelegate = authorNavigation }
            refreshing = false
            status = login.limited ? .failed(login.limitMessage) : .idle
            if refreshAfter { refresh() }
        }
    }

    func connect() {
        guard login.canStartRequest() else { status = .failed(login.limitMessage); return }
        connecting=true
        if isSpringer {
            if !refreshing && (login.canSignIn || browser.url == nil || navigation.failure != nil || isResearchPage(browser.url)) {
                refresh()
            }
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
    func refresh(quiet:Bool=false) {
        guard (!isSpringer || active), !refreshing else { return }
        guard login.canStartRequest() else { login.finish(); status = .failed(login.limitMessage); return }
        clock.started()
        refreshing = true
        status = .running("正在连接 " + login.portal.rawValue + "…")
        task = Task {
            defer {
                refreshing = false
                task = nil
                login.finish()
            }
            do {
                if isSpringer {
                    try await refreshSpringer()
                    return
                }
                guard let scriptURL = Bundle.main.url(forResource: "IEEEPortal", withExtension: "js") else {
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
                                              seconds: 65, timeoutMessage: "未读到 IEEE 投稿列表，请点 ↗ 查看")
                }
                if let known = snapshot?.manuscripts, !known.isEmpty,
                   Set(known.map(\.number)).isDisjoint(with: rows.map(\.number)),
                   Set(known.compactMap(\.boardID)).isDisjoint(with: rows.compactMap(\.boardID)) {
                    throw SubmissionReadError("IEEE 账号未返回原有稿件，已保留历史记录，请确认登录账号")
                }
                login.signedIn()
                let cached = snapshot?.manuscripts ?? []
                let previousByNumber = Dictionary(cached.map { ($0.number, $0) },
                                                  uniquingKeysWith: { first, _ in first })
                let previousByBoard = Dictionary(cached.compactMap { paper in
                    paper.boardID.map { ($0, paper) }
                }, uniquingKeysWith: { first, _ in first })
                for index in rows.indices {
                    let previous = previousByNumber[rows[index].number] ?? rows[index].boardID.flatMap { previousByBoard[$0] }
                    if let previous, previous.number.hasPrefix("pending:") || previous.originalNumber != nil {
                        rows[index].originalNumber = previous.originalNumber ?? previous.number
                    }
                    if rows[index].submittedAt == nil { rows[index].submittedAt = previous?.submittedAt }
                    rows[index].byline = previous?.byline
                    rows[index].authorRoles = previous?.authorRoles
                    rows[index].correspondingFromRule = previous?.correspondingFromRule
                }
                try Task.checkCancellation()
                // Publish the newly read submission list before checking each author's identity.
                try save(IEEESnapshot(date: Date(), manuscripts: rows))
                var unavailableAuthors = 0
                for index in rows.indices {
                    try Task.checkCancellation()
                    status = .running("正在核对 IEEE 作者身份 \(index + 1)/\(rows.count)…")
                    let row = rows[index]
                    let needsByline = !AuthorRole.secondAuthors.isEmpty && row.byline == nil &&
                        (row.category == .pending || row.category == .accepted) && row.overview != nil
                    if !needsByline && row.authorRoles != nil && row.overview == previousByNumber[row.number]?.overview &&
                        previousByNumber[row.number]?.status == row.status { continue }
                    try login.checkLimit()
                    let byline = await readByline(for: row.overview, script: script)
                    try login.checkLimit()
                    if byline == nil { unavailableAuthors += 1 }
                    if let byline {
                        rows[index].byline = byline
                        rows[index].reassign()
                    }
                }
                try Task.checkCancellation()
                // Preferences can change while the individual pages are loading.
                for index in rows.indices { rows[index].reassign() }
                try save(IEEESnapshot(date: Date(), manuscripts: rows))
                if unavailableAuthors > 0 {
                    status = .partial("投稿列表已更新 · \(unavailableAuthors) 篇作者身份未能重新核对")
                } else {
                    status = .succeeded(login.attempted ? "自动登录成功" : "已复用登录")
                }
            } catch {
                if login.limited { status = .failed(login.limitMessage); return }
                status = Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
                if !quiet && login.enabled && login.paused && login.needsAttention && !login.visible && !Task.isCancelled &&
                    browser.url.map(isLoginPage) == true { login.show(browser) }
            }
        }
    }

    private func isResearchPage(_ url: URL?) -> Bool {
        guard let url, Portal.springer.permits(url) else { return false }
        return url.host == "link.springernature.com" && url.path == "/home" ||
            url.host == "my-profile.springernature.com" && ["","/","/home","/research","/your-research"].contains(url.path)
    }

    nonisolated static func springerRows(_ json:String, previous:[IEEEManuscript]) throws -> [IEEEManuscript] {
        var rows = try JSONDecoder().decode([IEEEManuscript].self, from:Data(json.utf8))
        var ids=Set<String>()
        for i in rows.indices {
            rows[i].springer=true
            let paper=rows[i]
            guard !paper.title.isEmpty, !paper.publication.isEmpty, !paper.number.isEmpty,
                  !paper.status.isEmpty, paper.overview == nil, ids.insert(paper.attemptID).inserted
            else { throw SubmissionReadError("Springer Nature 列表不完整，已保留原记录") }
            if let old=previous.first(where: { $0.publication==paper.publication && ($0.number==paper.number ||
                ($0.number.hasPrefix("pending:") && $0.title==paper.title)) }) {
                rows[i].originalNumber=old.originalNumber ?? old.number
                rows[i].submittedAt=paper.submittedAt ?? old.submittedAt
            }
        }
        guard Set(rows.map(\.attemptID)).count == rows.count else { throw SubmissionReadError("请核对 Springer Nature 重复稿件") }
        if !previous.isEmpty && Set(rows.map(\.attemptID)).isDisjoint(with:previous.map(\.attemptID)) {
            throw SubmissionReadError("Springer Nature 未返回原有稿件，请核对账号，原记录已保留")
        }
        return rows.sorted { ($0.submittedAt ?? 0) > ($1.submittedAt ?? 0) }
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
                if let profile=login.springerFallback(for:navigation.unavailableURL) {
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
            let rows=try Self.springerRows(result,previous:snapshot?.manuscripts ?? [])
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

    private func save(_ latest: IEEESnapshot) throws {
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(latest).write(to: cache, options: .atomic)
        } catch {
            throw SubmissionReadError("写入本机投稿记录失败 · " + error.localizedDescription)
        }
        snapshot = latest
    }

    private func readByline(for url: URL?, script: String) async -> AuthorByline? {
        guard let url, url.scheme == "https", url.host == Self.dashboard.host,
              url.path.hasPrefix("/submission/submissionBoard/"), url.path.hasSuffix("/finalReview") else {
            return nil
        }
        let authors: [IEEEAuthor]
        do {
            authorNavigation.load(url, in: authorBrowser)
            guard let values: [IEEEAuthor] = try? await readPage(
                url, script: script, in: authorBrowser, navigation: authorNavigation,
                seconds: 9, timeoutMessage: "未读到稿件作者列表"
            ) else { return nil }
            authors = values
        }
        guard !authors.isEmpty else { return nil }
        return AuthorByline(names:authors.map(\.name), corresponding:authors.filter(\.corresponding).map(\.name), complete:true)
    }

    private func isLoginPage(_ url: URL) -> Bool {
        if isSpringer { return url.host=="idp.springernature.com" }
        return url.host == "services10.ieee.org" ||
            ((url.host == "www.ieee.org" || url.host == "ieee.org") && url.path.hasPrefix("/profile/"))
    }

    private func isLoginRedirect(_ url: URL) -> Bool {
        ["ieee-rex.scienceconnect.io", "scienceconnect.io"].contains(url.host)
            && url.path.hasPrefix("/proxy/api/")
    }

    private func readPage<T: Decodable>(_ url: URL, script: String, in browser: WKWebView,
                                        navigation: SubmissionNavigation, seconds: Int,
                                        timeoutMessage: String) async throws -> T {
        var deadline = ProcessInfo.processInfo.systemUptime + Double(seconds)
        let readingDashboard = url == Self.dashboard
        var enteredLogin = false
        var waitingForResult = false
        var returnedFromLogin = false
        var filterSince: TimeInterval?
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            try login.checkLimit()
            if let failure = navigation.failure { throw failure }
            if let current = browser.url, current.scheme == "https" {
                if readingDashboard, !enteredLogin, isLoginPage(current) || isLoginRedirect(current) {
                    enteredLogin = true
                    deadline = max(deadline, ProcessInfo.processInfo.systemUptime + 65)
                    status = .running("正在跳转 IEEE 登录…")
                }
                if browser.isLoading {
                    try await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                if isLoginPage(current) || (login.attempted && isLoginRedirect(current)) {
                    guard readingDashboard else { throw SubmissionReadError("IEEE 作者页需要验证") }
                    if login.visible && !login.canSignIn && !login.attempted { throw SubmissionReadError("请在 IEEE 窗口完成验证，再刷新") }
                    try await login.advance(browser)
                    if login.attempted && !waitingForResult {
                        waitingForResult = true
                        deadline = max(deadline, ProcessInfo.processInfo.systemUptime + 75)
                        status = .running("正在等待 IEEE 验证自动登录…")
                    }
                } else if current.host == Self.dashboard.host, current.path == url.path {
                    if readingDashboard, enteredLogin, !returnedFromLogin {
                        returnedFromLogin = true
                        deadline = ProcessInfo.processInfo.systemUptime + 45
                        status = .running("已返回 IEEE 投稿后台，正在读取列表…")
                    }
                    if let json = try? await browser.callAsyncJavaScript("return " + script, arguments: [:], in: nil, contentWorld: .defaultClient) as? String, !json.isEmpty {
                        if json == "rate-limited" {
                            login.limit()
                            throw SubmissionReadError(login.limitMessage)
                        }
                        if json.hasPrefix("filtered:") {
                            let field = String(json.dropFirst("filtered:".count))
                            let now = ProcessInfo.processInfo.systemUptime
                            if filterSince == nil { filterSince = now }
                            if now - (filterSince ?? now) >= 18 {
                                throw SubmissionReadError("IEEE " + field + "未能切换到全部，已保留旧记录")
                            }
                            status = .running("正在将 IEEE " + field + "切换到全部…")
                            try await Task.sleep(nanoseconds: 400_000_000)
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
        if let current = browser.url, isLoginPage(current) || isLoginRedirect(current) {
            throw SubmissionReadError("等待 IEEE 登录超时")
        }
        throw SubmissionReadError(timeoutMessage)
    }
}
