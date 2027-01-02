import AppKit
import SwiftUI
import WebKit

private struct SubmissionRow: Decodable {
    let number, title, status: String
    let reviews: Int?
    let averageRating: String?
    let decisionLink: URL?
    let forum: URL
    let authors: [String]
    let completeAuthors: Bool
}

private struct AuthorConsole: Decodable {
    let console, name: String
}

private struct OpenReviewAPIResult: Decodable {
    struct Submission: Decodable {
        let number, title: String
        let status: PaperStatus
        let reviews: Int
        let averageRating: String?
        let overallAssessments: [String]?
        let authors, correspondingAuthors: [String]?
        let submittedAt: Double?
    }

    let papers: [Submission]?
    let verifiedEmpty: Bool?
    let error: String?
}

extension Venue {
    var alertRows: [SubmissionChange] {
        (papers ?? []).map { paper in
            SubmissionChange(number:paper.number, status:paper.status.label,
                scores:[paper.averageRating ?? "", (paper.overallAssessments ?? []).sorted().joined(separator:",")],
                attemptID:attemptID(paper), reviews:ReviewCounts(reports:paper.reviews),
                announceNew:paper.status == .pending || paper.status == .accepted)
        }
    }
}

@MainActor
final class PaperStore: NSObject, ObservableObject, SubmissionRemoving {
    @Published var expanded: Set<String> = []
    @Published private(set) var snapshot: Snapshot
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle {
        didSet { if login.portal == .cmt { login.consoleFeedback(status) } }
    }
    private let cache: URL
    private let blocks: SubmissionBlocks
    let alerts: SubmissionAlertHistory
    let login: PortalLogin
    private lazy var browser: WKWebView = {
        let view = login.makeBrowser()
        view.navigationDelegate = navigation
        return view
    }()
    private let navigation = SubmissionNavigation()
    private var task: Task<Void, Never>?

    static func cmtStore() -> PaperStore {
        let file=AccountVault.location.deletingLastPathComponent().appendingPathComponent("cmt.json")
        return PaperStore(seed:Snapshot(date:"尚未同步",venues:[]),cache:file,portal:.cmt)
    }

    init(seed: Snapshot, cache: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PaperDeck/snapshot.json"), defaults: UserDefaults = .standard, accountID:UUID?=nil, portal:Portal = .openReview) {
        precondition(portal == .openReview || portal == .cmt)
        self.cache = cache
        blocks = SubmissionBlocks(defaults)
        alerts = SubmissionAlertHistory(defaults)
        login = PortalLogin(portal, defaults: defaults, accountID:accountID)
        snapshot = (try? JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: cache))) ?? seed
        super.init()
        snapshot.venues = snapshot.venues.filter { $0.isCMT == (portal == .cmt) }.map { filteredVenue($0) }
        reassignAuthors()
        if login.limited && (portal != .cmt || connected) { status = .failed(login.limitMessage) }
        login.onRetryReady = { [weak self] in
            guard let self, !self.refreshing, self.login.portal != .cmt || self.connected else { return }
            self.status = .retryReady
        }
        navigation.onLimit = { [weak self] retry in self?.login.limit(retry) }
        navigation.allowedMainURL = portal.permits
        if portal == .cmt {
            login.readConsole = { [weak self] in self?.refresh() }
            login.conferenceList = { [weak self] in
                guard let self, !self.refreshing else { return }
                guard self.login.canStartRequest() else {self.status = .failed(self.login.limitMessage);return}
                self.login.consoleFeedback(.idle)
                self.navigate(CMTConsole.home)
            }
        }
    }


    func reassignAuthors() {
        var updated = snapshot
        for i in updated.venues.indices {
            guard var papers = updated.venues[i].papers else { continue }
            for j in papers.indices { papers[j].reassign() }
            updated.venues[i].papers = papers
        }
        snapshot = updated
    }

    // CMT revisits previous consoles on refresh. Never seed a different
    // account with those consoles, even if it uses the same primary slot.
    private func retireCMTCache() throws {
        guard login.portal == .cmt, !snapshot.venues.isEmpty else { return }
        if FileManager.default.fileExists(atPath:cache.path) {
            let archive=cache.deletingLastPathComponent().appendingPathComponent("cmt-"+UUID().uuidString+".json")
            try FileManager.default.moveItem(at:cache,to:archive)
        }
        snapshot=Snapshot(date:"尚未同步",venues:[])
        needsBaseline=true
    }

    func resetLogin(refreshAfter:Bool) {
        guard !refreshing else { return }
        do { try retireCMTCache() }
        catch { status = .failed("无法归档原 CMT 账号的缓存"); return }
        clock.started()
        refreshing = true
        status = .running("正在清理旧会话…")
        Task {
            opened=false
            needsBaseline=true
            await login.clear([browser])
            browser = login.makeBrowser()
            browser.navigationDelegate = navigation
            refreshing = false
            status = login.limited && (login.portal != .cmt || connected) ? .failed(login.limitMessage) : .idle
            if refreshAfter { refresh() }
        }
    }

    private var needsBaseline = false
    private var opened = false
    var connected:Bool {
        if login.portal == .cmt {
            // A local console snapshot survives account deletion. Only a configured
            // account or a confirmed web session can opt back into bulk refresh.
            return login.enabled || login.dashboardConnected || login.accountID != nil
        }
        return opened || login.enabled || login.visible || snapshot.date != "尚未同步" || !snapshot.venues.isEmpty
    }
    func connect() {
        opened=true
        guard login.canStartRequest() else { status = .failed(login.limitMessage); return }
        if login.portal == .cmt {
            let hasForm = browser.url.map(login.portal.passwordPage) == true
            if !refreshing && (browser.url == nil || navigation.failure != nil || (!login.visible && !hasForm && !login.needsAttention && !login.paused)) {
                navigate(CMTConsole.home)
            }
            login.show(browser)
            if refreshing || hasForm { login.consoleFeedback(status) }
            return
        }
        if !refreshing && (browser.url == nil || navigation.failure != nil || browser.url?.path != "/login") {
            navigate(URL(string:"https://openreview.net/login")!)
        }
        login.show(browser)
    }

    private(set) var clock=SubmissionClock()
    func refresh(quiet:Bool=false, retryPaused:Bool=false, retrying:Bool=false) {
        guard !refreshing else { return }
        // Explicit “读取投稿” in an open CMT window is allowed to reconnect.
        guard login.portal != .cmt || connected || (!quiet && login.visible) else { return }
        guard login.canStartRequest() else { login.finish(); status = .failed(login.limitMessage); return }
        login.startRefresh(retrying:retrying)
        clock.started()
        refreshing = true
        status = .running("正在连接 " + login.portal.rawValue + "…")
        task = Task {
            defer {
                if !login.visible { browser.stopLoading() }
                login.finishRefresh(status, notBefore:navigation.failure?.retryAfter)
                refreshing = false
                task = nil
            }
            do {
                login.begin(retryPaused:retryPaused)
                if login.portal == .cmt {
                    try await refreshCMT(quiet:quiet)
                    return
                }
                try await authenticate()
                login.signedIn()
                let apiScript = Bundle.main.url(forResource: "OpenReviewPortal", withExtension: "js")
                    .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                // Capture once, before the first console is saved. New conferences in
                // later syncs can contain new papers even if their old list was empty.
                let hasBaseline = snapshot.date != "尚未同步" && !needsBaseline
                var targets = snapshot.venues
                var failures: [String] = []
                do {
                    status = .running("正在检查新的会议作者控制台…")
                    let discovered = try await discoverAuthorConsoles()
                    let known = Set(targets.map(\.console))
                    targets += discovered.filter { !known.contains($0.console) }.map {
                        Venue(name: $0.name, detail: "", console: $0.console,
                              pending: 0, withdrawn: 0, rejected: 0)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try login.checkLimit()
                    failures.append("新会议检查 · " + error.localizedDescription)
                }
                var completed = 0
                for venue in targets {
                    try Task.checkCancellation()
                    status = .running("正在读取 " + venue.displayName + "…")
                    do {
                        let updated = filteredVenue(try await refreshVenue(venue, apiScript: apiScript))
                        try Task.checkCancellation()
                        var venues = snapshot.venues
                        if let index = venues.firstIndex(where: { $0.console == venue.console }) {
                            venues[index] = updated
                        } else if updated.count > 0 {
                            venues.append(updated)
                        }
                        try save(venues: venues)
                        alerts.report(updated.displayName, before:venue.alertRows, after:updated.alertRows,
                                      hasBaseline:hasBaseline && (venue.papers != nil || venue.count == 0),
                                      notify:!needsBaseline)
                        completed += 1
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        try login.checkLimit()
                        failures.append(venue.displayName + " · " + error.localizedDescription)
                    }
                }
                try Task.checkCancellation()
                if completed > 0 { needsBaseline=false }
                if failures.isEmpty {
                    status = .succeeded(login.attempted ? "自动登录成功" : "已复用登录")
                } else if completed > 0 {
                    status = .partial("已更新 \(completed)/\(targets.count) 个会议 · " + failures.joined(separator: "；"))
                } else {
                    status = .failed(failures.joined(separator: "；"))
                }
            } catch {
                if login.limited { status = .failed(login.limitMessage); return }
                // A toolbar refresh is just as non-interactive as a scheduled one.
                status = (Task.isCancelled || error is CancellationError) ? .cancelled : .failed(error.localizedDescription)
            }
        }
    }

    func filteredVenue(_ venue: Venue) -> Venue {
        guard let papers = venue.papers else { return venue }
        let kept = blocks.keeping(papers, in: venue)
        return kept.count == papers.count ? venue : updatedVenue(venue, papers: kept)
    }

    func removeSubmissions(_ ids: Set<String>, mode: SubmissionRemoval) throws -> Set<String> {
        var venues = snapshot.venues
        var removed = Set<String>()
        var affected = [Int]()
        for (i, venue) in venues.enumerated() {
            guard let papers = venue.papers else { continue }
            let keep = papers.filter { paper in
                let id = venue.attemptID(paper)
                guard ids.contains(id) else { return true }
                removed.insert(id)
                return false
            }
            guard keep.count != papers.count else { continue }
            affected.append(i)
            // Keep an empty console as a future sync target.
            venues[i] = updatedVenue(venue, papers: keep)
        }
        guard !removed.isEmpty else { return [] }
        guard !refreshing else { throw SubmissionReadError(login.portal.rawValue + " 正在刷新，请稍后重试。") }
        let previous = snapshot
        try save(venues: venues, date: previous.date)
        if mode == .permanent { blocks.block(removed) }
        else {
            for i in affected {
                let source = previous.venues[i]
                alerts.report(source.displayName, before:source.alertRows, after:venues[i].alertRows,
                              hasBaseline:true, notify:false)
            }
        }
        return removed
    }

    private func save(venues: [Venue], date: String = SubmissionUpdateTime.format(Date())) throws {
        let next = Snapshot(date: date, venues: venues)
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(next).write(to: cache, options: .atomic)
        } catch {
            throw SubmissionReadError("写入本机投稿记录失败 · " + error.localizedDescription)
        }
        snapshot = next
    }

    private func discoverAuthorConsoles() async throws -> [AuthorConsole] {
        let home = URL(string: "https://openreview.net/")!
        if browser.url != home { navigate(home) }
        let script = #"""
        (() => {
          const heading = [...document.querySelectorAll('h1,h2,h3')]
            .find(element => element.textContent.trim() === 'Your Active Consoles');
          const section = heading?.closest('section');
          if (!section) return '';
          const consoles = new Map();
          for (const link of section.querySelectorAll('a[href]')) {
            const url = new URL(link.href);
            const id = url.searchParams.get('id');
            if (url.origin !== location.origin || url.pathname !== '/group' || !id?.endsWith('/Authors')) continue;
            const name = link.textContent.trim().replace(/\s+Authors$/, '')
                .replace(/^ACM TheWebConf\b/i, 'WWW');
            if (name) consoles.set(id, {console: id, name});
          }
          return consoles.size ? JSON.stringify([...consoles.values()]) : '';
        })()
        """#
        let json = try await waitForText(script, at: home, seconds: 15,
                                        timeoutMessage: "未读到 OpenReview 作者控制台列表")
        return try JSONDecoder().decode([AuthorConsole].self, from: Data(json.utf8))
    }

    private func navigate(_ url: URL) {
        guard !login.limited else { return }
        navigation.load(url, in: browser)
    }

    // Only inspect rendered OpenReview content. Passwords and session cookies stay in WebKit.
    private func waitForText(_ script: String, at url: URL, seconds: Int = 30,
                             timeoutMessage: String) async throws -> String {
        let deadline = ProcessInfo.processInfo.systemUptime + Double(seconds)
        let expectedQuery = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            try login.checkLimit()
            if let failure = navigation.failure { throw failure }
            if let current = browser.url, current.scheme == "https", current.host == "openreview.net",
               !browser.isLoading {
                if current.path == "/login" {
                    throw SubmissionReadError("OpenReview 会话已失效，请重新刷新")
                }
                let currentQuery = URLComponents(url: current, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if current.path == url.path && expectedQuery.allSatisfy(currentQuery.contains) {
                    if let result = try? await browser.evaluateJavaScript(script) as? String, !result.isEmpty {
                        return result
                    }
                }
            }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        if url.path == "/group",
           let loggedOut = try? await browser.evaluateJavaScript("!!document.querySelector('nav a[href^=\"/login\"]')") as? Bool,
           loggedOut {
            throw SubmissionReadError("OpenReview 需要重新登录")
        }
        if browser.isLoading { throw SubmissionReadError("页面仍在加载，已超过等待时间") }
        throw SubmissionReadError(timeoutMessage)
    }

    private func authenticate() async throws {
        let home = URL(string: "https://openreview.net/")!
        let auth = """
        (() => {
          const nav = document.querySelector('nav');
          if (/^\\s*(?:429\\b|too many requests\\b|rate limit exceeded\\b|访问次数过多|请求过于频繁)/im.test((document.body?.innerText || '').slice(0,600))) return 'rate-limited';
          if (nav?.querySelector('a[href="/activity"]') && nav.querySelector('a[href="/tasks"]')) return 'ready';
          if (nav?.querySelector('a[href^="/login"]')) return 'login';
          return '';
        })()
        """
        let entry = URL(string:"https://openreview.net/login")!
        if login.visible && browser.url?.path == "/login" { throw SubmissionReadError("请先在 OpenReview 窗口中完成验证") }
        navigate(home)
        var sentToLogin = false
        var navigatedHome = false
        let deadline = ProcessInfo.processInfo.systemUptime + 95
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            try login.checkLimit()
            if let failure = navigation.failure { throw failure }
            if let current=browser.url, Portal.openReview.permits(current), !browser.isLoading {
                let result = try? await browser.callAsyncJavaScript("return "+auth,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
                if result == "rate-limited" {
                    login.limit()
                    throw SubmissionReadError(login.limitMessage)
                }
                if result=="ready" {
                    if current.path == "/" { return }
                    if !navigatedHome { navigatedHome=true; navigate(home) }
                } else if current.path == "/login" {
                    if login.visible { throw SubmissionReadError("请在窗口完成 OpenReview 验证") }
                    status = .running("正在验证 OpenReview 登录…")
                    try await login.advance(browser)
                } else if result=="login" && !sentToLogin {
                    sentToLogin = true
                    navigate(entry)
                }
            }
            try await Task.sleep(nanoseconds:400_000_000)
        }
        throw SubmissionReadError("未能确认 OpenReview 登录，请点 ↗ 查看")
    }

    private func refreshVenue(_ previous: Venue, apiScript: String?) async throws -> Venue {
        guard let apiScript else { return try await refreshVenueFromWebPage(previous) }
        do {
            return try await refreshVenueFromAPI(previous, script: apiScript)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try login.checkLimit()
            let apiError = error.localizedDescription
            try Task.checkCancellation()
            status = .running("正在通过作者页读取 " + previous.displayName + "…")
            do {
                return try await refreshVenueFromWebPage(previous)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SubmissionReadError(apiError + " · " + error.localizedDescription)
            }
        }
    }

    private func refreshVenueFromAPI(_ previous: Venue, script: String) async throws -> Venue {
        let result = try await browser.callAsyncJavaScript(script, arguments: ["consoleID": previous.console],
                                                           in: nil, contentWorld: .defaultClient)
        try Task.checkCancellation()
        return try parseAPI(previous, result: result)
    }

    private func parseAPI(_ previous: Venue, result: Any?) throws -> Venue {
        guard let json = result as? String,
              let response = try? JSONDecoder().decode(OpenReviewAPIResult.self, from: Data(json.utf8)) else {
            throw SubmissionReadError("OpenReview 官方接口返回了无法识别的投稿记录")
        }
        if let error = response.error {
            if error.hasPrefix("rate-limited:") {
                login.limit(String(error.dropFirst("rate-limited:".count)))
                throw SubmissionReadError(login.limitMessage)
            }
            throw SubmissionReadError(error)
        }
        guard let rows = response.papers, !rows.isEmpty || previous.count == 0 || response.verifiedEmpty == true else {
            throw SubmissionReadError("OpenReview 官方接口未返回该会议的已有投稿")
        }
        if previous.count > 0, rows.isEmpty {
            throw SubmissionReadError("未找到原账号的稿件，已保留旧记录")
        }
        let previousPapers = Dictionary((previous.papers ?? []).map { ($0.number, $0) },
                                        uniquingKeysWith: { first, _ in first })
        let papers = rows.map { row in
            let cached = previousPapers[row.number]
            let assignment = AuthorRole.resolve(
                in: row.authors?.isEmpty == false ? row.authors : cached?.byline?.names,
                confirmedCorresponding: row.correspondingAuthors?.contains(where: AuthorRole.matches),
                previous: cached?.authorRoles ?? [], previouslyInferred: cached?.correspondingFromRule == true
            )
            let authors = row.authors?.isEmpty == false ? row.authors : cached?.byline?.names
            let byline = AuthorByline(names:authors, corresponding:row.correspondingAuthors ?? cached?.byline?.corresponding,
                                       complete:row.authors?.isEmpty == false || cached?.byline?.complete == true)
            return Paper(byline:byline, number: row.number, title: row.title, status: row.status, reviews: row.reviews,
                         averageRating: row.averageRating, overallAssessments: row.overallAssessments,
                         authorRoles: assignment.roles,
                         correspondingFromRule: assignment.inferred ? true : nil,
                         submittedAt: row.submittedAt ?? cached?.submittedAt)
        }
        return updatedVenue(previous, papers: papers)
    }

    private func refreshVenueFromWebPage(_ previous: Venue) async throws -> Venue {
        navigate(previous.url)
        let script = """
        (() => {
          const table = document.querySelector('#your-submissions table');
          if (!table || !table.tHead || !table.tBodies.length) return '';
          const headers = Array.from(table.tHead.rows[0].cells, c => c.textContent.trim());
          const decision = headers.indexOf('Decision'), reviews = headers.indexOf('Official Review');
          if (decision < 0 || reviews < 0 || !headers.includes('Submission Summary')) return '';
          const rows = Array.from(table.tBodies[0].rows);
          if (!rows.length || !rows.every(r => r.querySelector('a[href*="/forum?"]') && r.cells[decision])) return '';
          return JSON.stringify(rows.map(row => {
            const cell = row.cells[decision];
            const summary = row.cells[headers.indexOf('Submission Summary')];
            const title = summary.querySelector('a[href*="/forum?"]');
            const authors = Array.from(summary.querySelectorAll('.note-authors .text-nowrap'),
                author => author.innerText.trim());
            const completeAuthors = authors.length > 0 &&
              !Array.from(summary.querySelectorAll('a, button')).some(e => /more authors|[+][0-9]+ more/i.test(e.innerText));
            const reviewText = row.cells[reviews].innerText;
            const rating = reviewText.match(/^Average (?:Rating|Overall Assessment|Preliminary Recommendation) *: *([+-]?[0-9]+(?:[.][0-9]+)?)(?= |$)/im);
            const reviewCount = reviewText.match(/([0-9]+) Official Reviews? Submitted/i);
            const read = Array.from(cell.querySelectorAll('a')).find(a => a.href.includes('noteId='));
            return { number: row.cells[0].innerText.trim(), title: title.innerText.trim(), status: cell.innerText.trim(),
                     reviews: reviewCount ? Number(reviewCount[1]) : null,
                     averageRating: rating ? rating[1] : null,
                     decisionLink: read?.href || null,
                     forum: title.href, authors, completeAuthors };
          }));
        })()
        """
        // The console initially renders "No papers" before its authenticated query finishes.
        // All tracked consoles contain papers. Never replace one with a transient empty result.
        let json = try await waitForText(script, at: previous.url,
                                         timeoutMessage: "未读到作者控制台的投稿表格")
        let rows: [SubmissionRow]
        do {
            rows = try JSONDecoder().decode([SubmissionRow].self, from: Data(json.utf8))
        } catch {
            throw SubmissionReadError("投稿表格返回了无法识别的数据")
        }
        var papers: [Paper] = []
        for row in rows {
            try Task.checkCancellation()
            let label = row.status.lowercased()
            let status: PaperStatus
            if label.contains("withdrawn submission") { status = .withdrawn }
            else if label.contains("desk rejected submission") { status = .deskRejected }
            else if let url = row.decisionLink {
                guard url.scheme == "https", url.host == "openreview.net", url.path == "/forum",
                      let note = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "noteId" })?.value,
                      note.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
                else { throw SubmissionReadError("无法核对投稿 #" + row.number + " 的决定") }
                navigate(url)
                let decisionScript = """
                (() => {
                  const note = Array.from(document.querySelectorAll('[data-id], [id]'))
                    .find(e => e.getAttribute('data-id') === '\(note)' || e.id === '\(note)');
                  const text = note?.innerText || '';
                  const match = text.match(/(?:^|\\n)\\s*Decision:\\s*([^\\n]+)/i);
                  return match ? match[1].trim() : '';
                })()
                """
                let decision = try await waitForText(decisionScript, at: url,
                    timeoutMessage: "未读到投稿 #" + row.number + " 的正式决定").lowercased()
                if decision.contains("reject") { status = .rejected }
                else if decision.hasPrefix("accept") { status = .accepted }
                else { throw SubmissionReadError("投稿 #" + row.number + " 的正式决定无法识别") }
            } else if label.contains("no recommendation") {
                status = .pending
            } else { throw SubmissionReadError("投稿 #" + row.number + " 的状态无法识别") }
            let cached = previous.papers?.first(where: { $0.number == row.number })
            let forum = row.decisionLink ?? row.forum
            let corresponding = try? await correspondingAuthors(on: forum)
            var overallAssessments: [String]?
            if previous.isARR {
                if (status == .deskRejected || status == .withdrawn) && (row.reviews ?? 0) == 0 {
                    overallAssessments = []
                } else {
                    overallAssessments = try await readOverallAssessments(on: forum, number: row.number)
                }
            }
            let assignment = AuthorRole.resolve(
                in: row.authors.isEmpty ? cached?.byline?.names : row.authors,
                complete: row.authors.isEmpty ? cached?.byline?.complete == true : row.completeAuthors,
                confirmedCorresponding: corresponding?.contains(where:AuthorRole.matches),
                previous: cached?.authorRoles ?? [], previouslyInferred: cached?.correspondingFromRule == true
            )
            let byline = AuthorByline(names:row.authors.isEmpty ? cached?.byline?.names : row.authors,
                                      corresponding:corresponding ?? cached?.byline?.corresponding,complete:row.authors.isEmpty ? cached?.byline?.complete == true : row.completeAuthors)
            papers.append(Paper(byline:byline, number: row.number, title: row.title, status: status, reviews: row.reviews,
                                averageRating: row.averageRating, overallAssessments: overallAssessments,
                                authorRoles: assignment.roles,
                                correspondingFromRule: assignment.inferred ? true : nil,
                                submittedAt: cached?.submittedAt))
        }
        return updatedVenue(previous, papers: papers)
    }

    private func updatedVenue(_ previous: Venue, papers: [Paper]) -> Venue {
        let statistics = SubmissionCounts.from(papers.map { Optional($0.status) })
        let reviewed = papers.filter { $0.status == .pending && ($0.reviews ?? 0) > 0 }.count
        let counts = [(statistics.pending, "待定"), (statistics.accepted, "录用"),
                      (statistics.withdrawn, "撤稿"), (statistics.rejected, "拒稿")]
        var detail = counts.filter { $0.0 > 0 }.map { "\($0.0) 篇\($0.1)" }.joined(separator: "，")
        if reviewed > 0 { detail += "（\(reviewed) 篇待定稿已有评审）" }
        return Venue(name: previous.name, detail: detail, console: previous.console, pending: statistics.pending,
                     withdrawn: statistics.withdrawn, rejected: statistics.rejected,
                     accepted: statistics.accepted, papers: papers)
    }

    private func correspondingAuthors(on url: URL) async throws -> [String] {
        guard url.scheme == "https", url.host == "openreview.net", url.path == "/forum" else { return [] }
        if browser.url != url { navigate(url) }
        let script = #"""
        (() => {
          const fields = [...document.querySelectorAll('strong.note-content-field')]
            .filter(field => !field.closest('#forum-replies'));
          if (!fields.length) return '';
          const names = fields
            .filter(field => /^corresponding authors?(?: names?)?\s*:?$/i.test(field.innerText.trim()))
            .flatMap(field => {
              const value = field.parentElement.querySelector('.note-content-value');
              if (!value) return [];
              const links = [...value.querySelectorAll('a[href*="/profile?"]')];
              return links.length ? links.map(link => link.innerText.trim()) : value.innerText.split(/[,;\n]+/);
            });
          return JSON.stringify(names);
        })()
        """#
        let json = try await waitForText(script, at: url, seconds: 8, timeoutMessage: "未读到通讯作者")
        let names = try JSONDecoder().decode([String].self, from: Data(json.utf8))
        return names
    }

    private func readOverallAssessments(on url: URL, number: String) async throws -> [String] {
        guard url.scheme == "https", url.host == "openreview.net", url.path == "/forum" else {
            throw SubmissionReadError("无法核对投稿 #" + number + " 的元评审")
        }
        if browser.url != url { navigate(url) }
        let script = #"""
        (() => {
          const replies = [...document.querySelectorAll('#forum-replies > .note[data-id]')];
          if (!replies.length) return '';
          const metaReviews = replies.filter(note => note.querySelector('.invitation')?.textContent.trim() === 'Meta Review');
          const scores = metaReviews.flatMap(note => [...note.querySelectorAll('strong.note-content-field')]
            .filter(field => field.closest('.note') === note && /^Overall Assessment\s*:?$/i.test(field.innerText.trim()))
            .map(field => field.parentElement.querySelector('.note-content-value')?.innerText.match(/^\s*(\d+(?:\.\d+)?)(?=\s|=|:|$)/)?.[1] ?? ''));
          if (scores.some(score => !score || Number(score) < 1 || Number(score) > 5)) return '';
          return JSON.stringify(scores);
        })()
        """#
        let json = try await waitForText(script, at: url, seconds: 15,
                                         timeoutMessage: "未读到投稿 #" + number + " 的元评审列表")
        return try JSONDecoder().decode([String].self, from: Data(json.utf8))
    }
}

extension PaperStore {
    // Only enum values and counts are allowed in the explicit local diagnostic.
    private func cmtSummary(_ message: String) {
        guard CommandLine.arguments.contains("--refresh-cmt") else { return }
        FileHandle.standardError.write(Data(("CMT "+message+"\n").utf8))
    }

    // CMT is a set of per-conference Author Consoles. Only a stable, complete
    // author table can replace a conference. Other roles are never imported.
    private func readCMT(_ script:String, expected:String?) async throws -> CMTConsole {
        let deadline=ProcessInfo.processInfo.systemUptime + 48
        var prior:CMTConsole?
        var previousKind:CMTConsole.Kind?
        var waitingSince:TimeInterval?
        var waitingURL:URL?
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            try login.checkLimit()
            try await Task.sleep(for:.milliseconds(350))
            if let failure=navigation.failure { throw failure }
            guard let url=browser.url, login.portal.permits(url), !browser.isLoading else {
                prior=nil
                continue
            }
            if login.portal.passwordPage(url) {
                prior=nil
                try await login.advance(browser)
                continue
            }
            guard let text=try? await browser.callAsyncJavaScript(script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String,
                  browser.url==url, !browser.isLoading,
                  let page=try? JSONDecoder().decode(CMTConsole.self,from:Data(text.utf8)) else { continue }
            if previousKind != page.kind {
                previousKind = page.kind
                cmtSummary("page=\(page.kind.rawValue) incomplete=\(page.partial == true) rows=\(page.rows?.count ?? 0)")
            }
            if page.kind == .wait || page.kind == .login {
                prior=nil
                let now=ProcessInfo.processInfo.systemUptime
                if waitingURL != url || waitingSince == nil { waitingURL=url; waitingSince=now }
                if now-(waitingSince ?? now)>20 {break}
                continue
            }
            waitingSince=nil
            guard prior==page else {prior=page;continue}
            switch page.kind {
            case .role:
                throw SubmissionReadError("请切换至 Author Console 后点「读取投稿」")
            case .partial:
                throw SubmissionReadError("请清除筛选并选择 All 后重新读取")
            case .selectMine:
                throw SubmissionReadError("请在 My Conferences 中读取，或进入会议的 Author Console")
            case .list, .empty:
                guard expected == nil else {throw SubmissionReadError("未进入指定会议")}
            case .author,.emptyAuthor:
                guard let key=page.site, CMTConsole.url(key) != nil,
                      expected == nil || expected?.lowercased() == key.lowercased() else {
                    throw SubmissionReadError("会议与目标不一致")
                }
            default: throw SubmissionReadError("无法识别 CMT 作者页面")
            }
            return page
        }
        var reason = CMTConsole.Waiting.loading
        if let url=browser.url, login.portal.permits(url), !browser.isLoading,
           let fields=try? await browser.callAsyncJavaScript(CMTConsole.diagnose,arguments:[:],in:nil,contentWorld:.defaultClient) as? [String],
           browser.url == url, let value=fields.first, let parsed=CMTConsole.Waiting(rawValue:value) {
            reason=parsed
            let flags=fields.dropFirst().prefix(13).map { $0=="1" ? "1":"0" }.joined()
            cmtSummary("timeout=\(reason.rawValue) flags=\(flags)")
        }
        throw CMTConsole.Incomplete(reason:reason)
    }

    // Apply the normal removal, author, count, cache and notification rules
    // to CMT. Capture a single baseline for the whole multi-conference pass.
    func importCMT(_ page:CMTConsole, expected:String?, baseline:Bool) throws {
        guard login.portal == .cmt else { throw SubmissionReadError("平台不匹配") }
        var venues=snapshot.venues
        let venue=try page.venue(expected:expected,previous:venues)
        let updated=filteredVenue(updatedVenue(venue,papers:venue.papers ?? []))
        let prior=venues.first(where:{$0.console==venue.console})
        if let i=venues.firstIndex(where:{$0.console==venue.console}) { venues[i]=updated }
        else { venues.append(updated) }
        try save(venues:venues)
        alerts.report("CMT · "+updated.displayName,before:prior?.alertRows ?? [],after:updated.alertRows,
                      hasBaseline:baseline,notify:!needsBaseline)
    }

    private func refreshCMT(quiet:Bool) async throws {
        guard let path=Bundle.main.url(forResource:"CMTPortal",withExtension:"js"),
              let js=try? String(contentsOf:path,encoding:.utf8) else {throw SubmissionReadError("缺少 CMT 读取组件")}
        let script="return (\n"+js+"\n)"
        let readingWindow=login.visible && !quiet
        if !readingWindow { navigate(CMTConsole.home) }
        let first=try await readCMT(script,expected:nil)
        try await syncCMT(first,readingWindow:readingWindow) { key,link in
            self.navigate(link)
            return try await self.readCMT(script,expected:key)
        }
    }

    func syncCMT(_ first:CMTConsole, readingWindow:Bool,
                 load: (String,URL) async throws -> CMTConsole) async throws {
        guard login.portal == .cmt, [.author,.list,.empty,.emptyAuthor].contains(first.kind)
        else { throw SubmissionReadError("请从 CMT 作者控制台读取") }
        if let deck=AccountDeck.current, deck.cmt === self, !deck.primaryCMTAttached {
            try retireCMTCache()
        }
        let baseline=snapshot.date != "尚未同步" && !needsBaseline
        login.signedIn()
        if first.kind == .author {
            try importCMT(first,expected:nil,baseline:baseline)
            needsBaseline=false
            status = .succeeded("已读取当前会议")
            if readingWindow { login.hide() }
            return
        }
        guard first.kind == .list else {
            if snapshot.venues.isEmpty {
                try save(venues:[])
                needsBaseline=false
                status = .succeeded("暂无投稿")
            } else { status = .partial("未读到稿件，已保留本机记录") }
            return
        }
        let targets=first.targetSites(previous:snapshot.venues)
        cmtSummary("listed=\(first.sites?.count ?? 0) targets=\(targets.count)")
        var failures=[String](), completed=0, empty=0
        if first.partial == true { failures.append("会议列表不完整，请展开 My Conferences 后读取") }
        for key in targets {
            try Task.checkCancellation()
            try login.checkLimit()
            guard let link=CMTConsole.url(key) else {continue}
            status = .running("正在读取 "+key+"…")
            do {
                let page=try await load(key,link)
                if page.kind == .emptyAuthor {
                    if snapshot.venues.contains(where:{$0.console.lowercased()=="cmt:"+key.lowercased() && $0.count>0}) {
                        failures.append(key+" · 未读到投稿，已保留本机记录")
                    } else { empty+=1 }
                    continue
                }
                try importCMT(page,expected:key,baseline:baseline)
                completed+=1
            } catch is CancellationError { throw CancellationError() }
            catch {
                try login.checkLimit()
                cmtSummary("failed navigation=\(navigation.failure != nil) attention=\(login.needsAttention) login=\(browser.url?.path == "/User/Login")")
                failures.append(key+" · "+error.localizedDescription)
                if (error as? CMTConsole.Incomplete)?.stop == true || login.needsAttention || login.paused || browser.url?.path == "/User/Login" || navigation.failure != nil { break }
            }
        }
        cmtSummary("updated=\(completed) empty=\(empty) issues=\(failures.count)")
        if completed==0 && failures.isEmpty && snapshot.venues.isEmpty {
            try save(venues:[])
            needsBaseline=false
        }
        if completed>0 { needsBaseline=false }
        if let issue=failures.min(by:{SubmissionIssue.classify($0).rawValue < SubmissionIssue.classify($1).rawValue}) {
            let message="已核对 \(completed+empty)/\(targets.count) 个会议 · "+issue
            status = completed>0 ? .partial(message) : .failed(message)
        } else {
            status = .succeeded(completed>0 ? "已更新 \(completed) 个会议" : "暂无投稿")
            if readingWindow { login.hide() }
        }
    }
}
