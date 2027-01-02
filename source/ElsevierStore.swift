import AppKit
import Combine
import SwiftUI
import WebKit

struct ElsevierPaper: Codable {
    let title, status, number, publication: String
    let firstAuthor, correspondingAuthor, submittedOn: String?
    let reviewsCompleted, reviewsAccepted, reviewsInvited, lastReviewActivity: String?

    // Publisher calendar date, independent of the local refresh timestamp.
    var statusUpdatedOn: String?

    var alertRow: SubmissionChange {
        SubmissionChange(number:number,status:status,attemptID:removalID,
                         reviews:ReviewCounts(invited:reviewsInvited,accepted:reviewsAccepted,completed:reviewsCompleted),
                         announceNew:category == .pending || category == .accepted)
    }

    var category: PaperStatus {
        let label = status.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if label.contains("withdrawn") { return .withdrawn }
        if label.contains("desk reject") { return .deskRejected }
        if label == "completed - accept/reject" { return .pending }
        if label.hasPrefix("reject") || label.hasPrefix("completed - reject") { return .rejected }
        if label == "accepted" || label == "accept" || label.hasPrefix("completed - accept") ||
            label.hasPrefix("published") { return .accepted }
        return .pending
    }

    var authorRoles: [AuthorRole] {
        var roles: [AuthorRole] = []
        if let firstAuthor, AuthorRole.matches(firstAuthor) { roles.append(.first) }
        if let correspondingAuthor, AuthorRole.matches(correspondingAuthor) { roles.append(.corresponding) }
        return roles
    }

    var seriesID: String {
        let baseNumber = number.uppercased().replacingOccurrences(of: "R[0-9]+$", with: "", options: .regularExpression)
        return publication.lowercased() + ":" + baseNumber
    }

    var revision: Int {
        guard let suffix = number.range(of: "R[0-9]+$", options: [.regularExpression, .caseInsensitive]) else { return 0 }
        return Int(number[suffix].dropFirst()) ?? 0
    }

    var submissionDate: Date? { Self.calendarDate(submittedOn) }

    private static func calendarDate(_ submittedOn: String?) -> Date? {
        guard let submittedOn else { return nil }
        let date = submittedOn.replacingOccurrences(of: "(?<=\\d)(st|nd|rd|th)\\b", with: "", options: .regularExpression)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT:0)
        for pattern in ["d MMMM yyyy","yyyy-MM-dd","MMM d, yyyy","d MMM yyyy","dd-MMM-yyyy"] {
            formatter.dateFormat = pattern
            if let parsed=formatter.date(from:date) {return parsed}
        }
        return nil
    }

    static func calendarDay(_ value: String?) -> String? {
        guard let date = calendarDate(value) else { return nil }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withFullDate, .withDashSeparatorInDate]
        return format.string(from: date)
    }

    var progress: WidgetSnapshot.ElsevierProgress {
        .init(updated:Self.calendarDay(statusUpdatedOn), completed:reviewsCompleted,
              accepted:reviewsAccepted, invited:reviewsInvited)
    }
}

struct ElsevierEntry: Codable, Identifiable {
    let trackingURL: URL
    var paper: ElsevierPaper?
    var updatedAt: Date?
    var error: String?
    var temporarilyRemoved: Bool? = nil
    enum Pause: String, Codable {
        case verification, query
        var hint: String {
            switch self {
            case .verification: return "等待安全验证，已暂停自动复查。"
            case .query: return "详情页已失效，请重新查询。"
            }
        }
    }
    var pause: Pause?
    var resultURL: URL? {
        guard trackingURL.host == ElsevierLinks.china, trackingURL.path == ElsevierLinks.statusPath,
              ElsevierLinks.destination(trackingURL.absoluteString) == trackingURL else { return nil }
        return trackingURL
    }
    var action: String {
        switch pause {
        case .verification: return "继续验证"
        case .query: return "重新查询"
        case nil: return "复查"
        }
    }
    var id: String { trackingURL.absoluteString + "#" + (paper?.attemptID ?? "") }

    // Keep the manuscript from pre-migration caches, never navigate the old capability URL.
    var manualEntry: ElsevierEntry? {
        guard let paper, temporarilyRemoved != true else { return nil }
        if trackingURL.host == "track.authorhub.elsevier.com" {
            return ElsevierEntry(trackingURL: ElsevierLinks.query, paper: paper, updatedAt: updatedAt)
        }
        return ElsevierLinks.destination(trackingURL.absoluteString) == trackingURL ? self : nil
    }
}

struct ElsevierReadResult: Decodable {
    let paper: ElsevierPaper?
    let error: String?
    let papers: [ElsevierPaper]?
}

@MainActor
final class ElsevierStore: NSObject, ObservableObject, SubmissionRemoving {
    @Published private var savedEntries: [ElsevierEntry] = []
    private var hasBaseline = false
    var entries: [ElsevierEntry] { savedEntries }
    private let blocks: SubmissionBlocks
    private let alerts: SubmissionAlertHistory
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle
    private let cache: URL
    private let defaults: UserDefaults
    private lazy var queryData = WKWebsiteDataStore.nonPersistent()
    private var journalSessions = [URL: WKWebsiteDataStore]()

    init(cache: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PaperDeck/elsevier.json"), defaults: UserDefaults = .standard) {
        self.cache = cache
        self.defaults = defaults
        retryAt = defaults.object(forKey:Self.cooldownKey) as? Date ?? .distantPast
        blocks = SubmissionBlocks(defaults)
        alerts = SubmissionAlertHistory(defaults)
        super.init()
        if let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode([ElsevierEntry].self, from: data) {
            // An intentionally emptied list already completed its first import.
            hasBaseline = saved.isEmpty || saved.contains { $0.paper != nil }
            savedEntries = saved.compactMap(\.manualEntry).filter { entry in
                guard let paper = entry.paper else { return false }
                return !blocks.contains(paper.removalID)
            }
            if let hint = pauseHint { status = .failed(hint) }
        }
    }

    var papers: [ElsevierPaper] { entries.compactMap(\.paper) }
    var updatedAt: Date? { entries.compactMap(\.updatedAt).max() }
    var sortedEntries: [ElsevierEntry] {
        entries.sorted {
            let left = $0.paper?.submissionDate ?? $0.updatedAt ?? .distantPast
            let right = $1.paper?.submissionDate ?? $1.updatedAt ?? .distantPast
            return left > right
        }
    }

    private var lookup: ElsevierLookup?
    private static let cooldownKey = "elsevierRetryAt"
    private var retryAt: Date
    private func limited(until seconds:Double?) {
        retryAt = max(retryAt, Date().addingTimeInterval(max(60,seconds ?? 900)))
        defaults.set(retryAt,forKey:Self.cooldownKey)
    }
    private var form: ElsevierQueryWindow?
    var busy: Bool { refreshing || form != nil }
    let didImport = PassthroughSubject<ElsevierEntry, Never>()

    func addSubmission() { showQuery() }

    private func showQuery(_ entry: ElsevierEntry? = nil) {
        if let form { form.show(); return }
        guard !refreshing else { lookup?.show(); return }
        let panel = ElsevierQueryWindow()
        panel.dataStore = queryData
        if let entry, let paper = entry.paper {
            panel.draft.number = paper.number
        }
        panel.canRequest = { [weak self] in Date() >= (self?.retryAt ?? .distantFuture) }
        panel.onLimit = { [weak self] in self?.limited(until: $0) }
        panel.receive = { [weak self] url, paper in
            guard let self else { throw SubmissionReadError("窗口已关闭") }
            try importPapers([paper], from: url)
        }
        panel.closed = { [weak self] in self?.form = nil }
        form = panel
        panel.show()
    }

    func importPapers(_ incoming: [ElsevierPaper], from address: URL) throws {
        guard ElsevierLinks.destination(address.absoluteString) == address else {
            throw SubmissionReadError("请使用稿号查询或期刊作者列表。")
        }
        let rows = incoming.filter { !blocks.contains($0.removalID) }
        guard !rows.isEmpty else { throw SubmissionReadError("这些稿件已在本机永久删除，不再添加。") }
        let merged = Self.combining(savedEntries, rows: rows, from: address)
        try save(merged)
        status = pauseHint.map(SubmissionRefreshStatus.partial) ?? .succeeded("已读取 \(rows.count) 篇")
        if let first = rows.first, let match = merged.first(where: {
            guard let paper = $0.paper else { return false }
            return paper.seriesID == first.seriesID ||
                (paper.number.caseInsensitiveCompare(first.number) == .orderedSame &&
                 SubmissionIndex.titleKey(paper.title) == SubmissionIndex.titleKey(first.title))
        }) {
            didImport.send(match)
        }
    }

    // Only a result returned by the publisher can be monitored. No names or
    // consent are available on this path, even if the site redirects to the form.
    private var pauseHint: String? { entries.lazy.compactMap { $0.pause?.hint }.first }
    var canRefresh: Bool { entries.contains { $0.resultURL != nil && $0.pause == nil } }
    private var lastAttempt = [String:Date]()
    private var retries = [String:SubmissionRetry]()
    var nextRetry: SubmissionRetry? { retries.values.min { $0.earliest < $1.earliest } }
    private func backgroundJob(_ entry: ElsevierEntry, at now: Date) -> SubmissionClock.Background? {
        let last = max(entry.updatedAt ?? .distantPast, lastAttempt[entry.id] ?? .distantPast)
        return SubmissionClock(now:last).background(at:now, pending:retries[entry.id])
    }
    private var monitor: Task<Void,Never>?
    var presentVerification: (ElsevierQueryWindow) -> Void = { $0.show() }
    var canInteract: () -> Bool = { MacAutoLogin.unlocked && !Preferences.editingSecrets && NSApp.modalWindow == nil }
    typealias ReadResult = @MainActor (ElsevierQuerySession, ElsevierQueryInput, URL, () throws -> Void) async throws -> (URL, ElsevierPaper)
    var readResult: ReadResult = { session, input, url, verify in
        try await session.search(input, saved:url, verify:verify)
    }

    @discardableResult
    func refresh(automatic: Bool, only selected: ElsevierEntry? = nil, now: Date = Date()) -> Task<Void,Never>? {
        guard !busy, !entries.isEmpty,
              !automatic || (SubmissionClock.enabled(defaults) && canInteract()) else { return nil }
        guard now >= retryAt else {
            if !automatic { status = .failed("Elsevier 暂时限流，请稍后再试。") }
            return nil
        }
        let batch = entries.filter { entry in
            guard entry.resultURL != nil, let paper = entry.paper else { return false }
            if let selected { return entry.id == selected.id && entry.pause != .query }
            guard entry.pause == nil else { return false }
            guard automatic else { return true }
            return paper.category == .pending && backgroundJob(entry, at:now) != nil
        }
        guard !batch.isEmpty else { return nil }
        refreshing = true
        status = .running("正在复查 Elsevier 投稿")
        let task = Task { @MainActor [self] in
            defer { refreshing = false; monitor = nil }
            var updated = 0
            var problem: String?
            var prompted = false
            for (i, entry) in batch.enumerated() {
                if i > 0 {
                    try? await Task.sleep(for:.seconds(2))
                    status = .running("正在复查 Elsevier 投稿")
                }
                guard !Task.isCancelled, Date() >= retryAt,
                      !automatic || (SubmissionClock.enabled(defaults) && canInteract()) else { break }
                guard let url = entry.resultURL, let paper = entry.paper,
                      savedEntries.contains(where:{ $0.id == entry.id }) else { continue }
                let retrying = automatic && backgroundJob(entry, at:now) == .retry
                let previous = retries.removeValue(forKey:entry.id)
                lastAttempt[entry.id] = now
                let session = ElsevierQuerySession(dataStore:queryData)
                session.onLimit = { [weak self] seconds in self?.limited(until:seconds) }
                var challenged = false
                defer {
                    form?.closed = {}
                    form?.cancel()
                    form = nil
                    session.stop()
                }
                do {
                    let input = ElsevierQueryInput(number:paper.number)
                    let (address, fresh) = try await readResult(session,input,url) {
                        guard canInteract() else { throw CancellationError() }
                        challenged = true
                        // Never stack prompts or interrupt again after dismissal.
                        guard !retrying, !prompted, selected != nil || !entries.contains(where:{ $0.pause == .verification }) else {
                            throw CancellationError()
                        }
                        prompted = true
                        status = .running("请完成 Elsevier 安全验证")
                        let panel = ElsevierQueryWindow()
                        panel.closed = { [weak self] in self?.monitor?.cancel() }
                        form = panel
                        panel.prepareChallenge(session,number:paper.number)
                        presentVerification(panel)
                    }
                    try Task.checkCancellation()
                    guard input.matches(fresh.number), address.host == ElsevierLinks.china,
                          ElsevierLinks.destination(address.absoluteString) == address else {
                        throw SubmissionReadError("稿件或详情页不匹配，已保留上次结果。")
                    }
                    // Save normally for alerts/widget updates, without selecting or expanding a row.
                    try save(Self.combining(savedEntries, rows:[fresh], from:address))
                    updated += 1
                    status = .running("已复查 \(updated) 篇")
                } catch {
                    let pause: ElsevierEntry.Pause? = session.returnedToForm ? .query : (challenged ? .verification : nil)
                    if let pause, let idx = savedEntries.firstIndex(where:{ $0.id == entry.id }) {
                        var current = savedEntries
                        current[idx].pause = pause
                        do { try save(current); problem = pause.hint }
                        catch { savedEntries = current; problem = "暂停复查的设置未能写入本机。" }
                    } else {
                        let failure = error as? SubmissionReadError
                        let message = failure?.message ?? "暂未更新，已保留上次结果。"
                        problem = message
                        if !Task.isCancelled, Date() >= retryAt, paper.category == .pending, SubmissionClock.enabled(defaults) {
                            retries[entry.id] = SubmissionRetry(.failed(message), previous:retrying ? previous : nil,
                                                                now:max(Date(),now), notBefore:failure?.retryAfter)
                        }
                    }
                    if challenged || Task.isCancelled || Date() < retryAt { break }
                }
            }
            if let issue = problem ?? pauseHint {
                status = updated == 0 ? .failed(issue) : .partial(issue)
            } else {
                status = updated > 0 ? .succeeded("已复查 \(updated) 篇") : .cancelled
            }
        }
        monitor = task
        return task
    }

    // Retain the old author-list workflow only for already saved journal records.
    func recheck(_ entry: ElsevierEntry) {
        if let form { form.show(); return }
        guard !refreshing else { lookup?.show(); return }
        let url = entry.trackingURL
        guard ElsevierLinks.destination(url.absoluteString) == url else { return }
        if url.host == ElsevierLinks.china {
            if entry.resultURL == nil || entry.pause == .query { showQuery(entry) }
            else { refresh(automatic:false, only:entry) }
            return
        }
        guard url.host == ElsevierLinks.manager else { return }
        refreshing = true
        let previous = status
        status = .running("请在期刊作者列表中点「读取投稿」")
        let data = journalSessions[url] ?? .nonPersistent()
        journalSessions[url] = data
        lookup = ElsevierLookup(entry:url, dataStore:data, receive:{ [weak self] address, rows in
            guard let self else { throw SubmissionReadError("窗口已关闭") }
            try importPapers(rows, from: address)
        }, closed:{ [weak self] imported in
            self?.lookup = nil
            self?.refreshing = false
            if !imported { self?.status = previous }
        })
        lookup?.show()
    }

    // Only replace a matching revision. Prefer a specific status page over a generic form.
    nonisolated static func combining(_ saved:[ElsevierEntry],rows:[ElsevierPaper],from address:URL) -> [ElsevierEntry] {
        var next=saved
        for row in rows {
            let number=row.number.lowercased()
            let matches=next.indices.filter { i in
                guard let paper=next[i].paper else {return false}
                return paper.seriesID==row.seriesID || (paper.number.lowercased()==number &&
                    SubmissionIndex.titleKey(paper.title)==SubmissionIndex.titleKey(row.title))
            }
            if let i=matches.max(by:{(next[$0].paper?.revision ?? 0)<(next[$1].paper?.revision ?? 0)}),
               let old=next[i].paper {
                if old.revision>row.revision {continue}
                let same=old.number.lowercased()==number
                let previous = next[i].trackingURL
                let keep = same && previous.path == ElsevierLinks.statusPath && address == ElsevierLinks.query
                let p=ElsevierPaper(title:row.title,status:row.status,number:same ? old.number : row.number,
                    publication:same && address.host == ElsevierLinks.manager ? old.publication : row.publication,firstAuthor:row.firstAuthor ?? old.firstAuthor,
                    correspondingAuthor:row.correspondingAuthor ?? old.correspondingAuthor,submittedOn:row.submittedOn ?? old.submittedOn,
                    reviewsCompleted:row.reviewsCompleted,reviewsAccepted:row.reviewsAccepted,reviewsInvited:row.reviewsInvited,
                    lastReviewActivity:row.lastReviewActivity, statusUpdatedOn:row.statusUpdatedOn)
                let link=keep ? previous : address
                for slot in matches.reversed() { next.remove(at:slot) }
                next.append(ElsevierEntry(trackingURL:link,paper:p,updatedAt:Date()))
            } else {
                next.append(ElsevierEntry(trackingURL:address,paper:row,updatedAt:Date()))
            }
        }
        return next
    }

    func removeSubmissions(_ ids: Set<String>, mode: SubmissionRemoval) throws -> Set<String> {
        var removed = [ElsevierPaper]()
        let next = savedEntries.filter { entry in
            guard entry.temporarilyRemoved != true, let paper = entry.paper,
                  ids.contains(paper.attemptID) else { return true }
            removed.append(paper)
            return false
        }
        guard !removed.isEmpty else { return [] }
        guard !busy else { throw SubmissionReadError("Elsevier 正在查询，请完成或取消后重试。") }
        try save(next)
        if mode == .permanent { blocks.block(Set(removed.map(\.removalID))) }
        status = pauseHint.map(SubmissionRefreshStatus.partial) ?? .idle
        return Set(removed.map(\.attemptID))
    }

    private func save(_ next: [ElsevierEntry]) throws {
        do {
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(next).write(to: cache, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cache.path)
        } catch {
            throw SubmissionReadError("写入本机 Elsevier 投稿记录失败 · " + error.localizedDescription)
        }
        let before=papers.map(\.alertRow)
        // An import, revision, pause or removal invalidates the old retry.
        let remaining = Set(next.map(\.id))
        lastAttempt = lastAttempt.filter { remaining.contains($0.key) }
        if !retries.isEmpty {
            for item in next where retries[item.id] != nil {
                if item.pause != nil || savedEntries.first(where: { $0.id == item.id })?.updatedAt != item.updatedAt {
                    retries[item.id] = nil
                }
            }
            retries = retries.filter { remaining.contains($0.key) }
        }
        savedEntries = next
        alerts.report("Elsevier", before:before, after:papers.map(\.alertRow), hasBaseline:hasBaseline)
        if next.contains(where:{ $0.paper != nil }) { hasBaseline=true }
    }
}

// Manual official-site lookup. There is no script bridge or password manager in this view.
@MainActor
private final class ElsevierLookup: NSObject, NSWindowDelegate, WKNavigationDelegate {
    let entry:URL
    let receive:(URL,[ElsevierPaper]) throws -> Void
    let closed:(Bool)->Void
    private let web:WKWebView
    private let window=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:650),
        styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
    private let note=NSTextField(wrappingLabelWithString:"")
    private let read=NSButton(title:"读取投稿",target:nil,action:nil)
    private var imported=false
    private var generation=0
    init(entry:URL,dataStore:WKWebsiteDataStore,receive:@escaping (URL,[ElsevierPaper]) throws -> Void,closed:@escaping (Bool)->Void){
        self.entry=entry; self.receive=receive; self.closed=closed
        let config=WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        web=WKWebView(frame:.zero,configuration:config)
        super.init()
        window.delegate=self
        window.isReleasedWhenClosed=false
        window.title="PaperDeck · "+(entry.host ?? "Elsevier")
        window.minSize=NSSize(width:620,height:460)
        web.navigationDelegate=self
        web.allowsBackForwardNavigationGestures=true
        let reset=NSButton(title:"期刊首页",target:self,action:#selector(startOver))
        read.target=self;read.action=#selector(importResult)
        read.bezelColor = .systemPink
        note.stringValue = "在期刊官网选择 Author，打开 Submissions Being Processed 等作者列表。仅读取当前页，之后可点「官网复查」。"
        note.font = .systemFont(ofSize:12)
        note.setContentHuggingPriority(.defaultLow,for:.horizontal)
        note.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let bar=NSStackView(views:[reset,note,read])
        let content=window.contentView!
        for view in [bar,web] as [NSView] { view.translatesAutoresizingMaskIntoConstraints=false;content.addSubview(view) }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo:content.topAnchor,constant:10),bar.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:12),
            bar.trailingAnchor.constraint(equalTo:content.trailingAnchor,constant:-12),bar.heightAnchor.constraint(greaterThanOrEqualToConstant:38),
            web.topAnchor.constraint(equalTo:bar.bottomAnchor,constant:10),web.bottomAnchor.constraint(equalTo:content.bottomAnchor),
            web.leadingAnchor.constraint(equalTo:content.leadingAnchor),web.trailingAnchor.constraint(equalTo:content.trailingAnchor)
        ])
        window.center()
        web.load(URLRequest(url:entry))
    }
    func show(){ NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil) }
    @objc private func startOver(){web.load(URLRequest(url:entry))}
    func windowWillClose(_ notification:Notification){
        generation+=1;web.stopLoading();web.navigationDelegate=nil;closed(imported)
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        guard action.targetFrame != nil else {decisionHandler(.cancel);return}
        if action.targetFrame?.isMainFrame == true {
            guard let url=action.request.url,let parts=URLComponents(url:url,resolvingAgainstBaseURL:false),
                  ElsevierLinks.secure(parts),let host=parts.host?.lowercased(),
                    [ElsevierLinks.manager,"id.elsevier.com","auth.elsevier.com"].contains(host)
            else {note.stringValue="未打开非投稿站点，请在官方页面查询。";decisionHandler(.cancel);return}
            generation+=1;read.isEnabled=true;window.title="PaperDeck · "+host
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
        if (error as NSError).code != NSURLErrorCancelled {note.stringValue="官网暂时无法打开。请稍后重试，已保留本机记录。"}
    }
    @objc private func importResult(){
        guard let page=web.url,let parts=URLComponents(url:page,resolvingAgainstBaseURL:false),ElsevierLinks.secure(parts),
                ElsevierLinks.destination(page.absoluteString)==entry,
              let file=Bundle.main.url(forResource:"ElsevierPortal",withExtension:"js"),
              let script=try? String(contentsOf:file,encoding:.utf8)
        else {note.stringValue="请先完成官网验证并打开投稿详情或作者列表。";return}
        let target=entry
        let ticket=generation
        read.isEnabled=false
        Task { [weak self] in
            guard let self else {return}
            let raw=try? await web.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
            guard ticket==generation else {return}
            read.isEnabled=true
            guard web.url==page,let raw,let result=try? JSONDecoder().decode(ElsevierReadResult.self,from:Data(raw.utf8)) else {
                note.stringValue="请在官网完成验证，等稿件详情加载后再点「读取投稿」。";return
            }
            if let error=result.error {note.stringValue=error;return}
            let papers=result.papers ?? result.paper.map{[$0]} ?? []
            guard !papers.isEmpty,papers.count<=5000,papers.allSatisfy({!$0.title.isEmpty && !$0.status.isEmpty && !$0.number.isEmpty && !$0.publication.isEmpty})
            else {note.stringValue="未读到完整稿件，已保留本机记录。";return}
            do {try receive(target,papers);imported=true;window.close()}
            catch {note.stringValue="保存失败，已保留原有记录。"}
        }
    }
}
