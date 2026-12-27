import AppKit
import Combine
import SwiftUI
import WebKit

struct ElsevierPaper: Codable {
    let title, status, number, publication: String
    let firstAuthor, correspondingAuthor, submittedOn: String?
    let reviewsCompleted, reviewsAccepted, reviewsInvited, lastReviewActivity: String?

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

    var submissionDate: Date? {
        guard let submittedOn else { return nil }
        let date = submittedOn.replacingOccurrences(of: "(?<=\\d)(st|nd|rd|th)\\b", with: "", options: .regularExpression)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["d MMMM yyyy","yyyy-MM-dd","MMM d, yyyy","d MMM yyyy","dd-MMM-yyyy"] {
            formatter.dateFormat = pattern
            if let parsed=formatter.date(from:date) {return parsed}
        }
        return nil
    }
}

struct ElsevierEntry: Codable, Identifiable {
    let trackingURL: URL
    var paper: ElsevierPaper?
    var updatedAt: Date?
    var error: String?
    var temporarilyRemoved: Bool? = nil
    var automatic: Bool { trackingURL.host == ElsevierLinks.hub }
    var id: String { automatic ? trackingURL.absoluteString : trackingURL.absoluteString + "#" + (paper?.attemptID ?? "") }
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
    var entries: [ElsevierEntry] { savedEntries.filter { $0.temporarilyRemoved != true } }
    private let blocks: SubmissionBlocks
    private let alerts: SubmissionAlertHistory
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle
    private let cache: URL
    private lazy var browser: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 720), configuration: configuration)
        view.navigationDelegate = navigation
        return view
    }()
    private let navigation = SubmissionNavigation()

    init(cache: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PaperDeck/elsevier.json"), defaults: UserDefaults = .standard) {
        self.cache = cache
        blocks = SubmissionBlocks(defaults)
        alerts = SubmissionAlertHistory(defaults)
        super.init()
        navigation.allowedMainURL = { ElsevierLinks.hubID($0.absoluteString) != nil }
        navigation.onLimit = { [weak self] retry in
            self?.limited(until:Double(retry ?? ""))
        }
        if let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode([ElsevierEntry].self, from: data) {
            // An intentionally emptied list already completed its first import.
            hasBaseline = saved.isEmpty || saved.contains { $0.paper != nil }
            savedEntries = saved.filter {
                if let paper = $0.paper, blocks.contains(paper.removalID) { return false }
                let url=$0.trackingURL
                return ElsevierLinks.destination(url.absoluteString)==url && ($0.automatic || $0.paper != nil)
            }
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
    private var retryAt = Date.distantPast
    private func limited(until seconds:Double?) {
        retryAt = Date().addingTimeInterval(max(60,seconds ?? 900))
    }
    private var form: ElsevierQueryWindow?
    var busy: Bool { refreshing || form != nil }
    let didImport = PassthroughSubject<ElsevierEntry, Never>()

    func addSubmission() { showQuery() }

    private func showQuery(_ entry: ElsevierEntry? = nil) {
        if let form { form.show(); return }
        guard !refreshing else { lookup?.show(); return }
        let panel = ElsevierQueryWindow()
        if let entry, let paper = entry.paper {
            panel.draft.number = paper.number
            if entry.trackingURL.path == ElsevierLinks.statusPath { panel.savedStatus = entry.trackingURL }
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
        let rows = incoming.filter { !blocks.contains($0.removalID) }
        guard !rows.isEmpty else { throw SubmissionReadError("这些稿件已在本机永久删除，不再添加。") }
        let merged = Self.combining(savedEntries, rows: rows, from: address)
        try save(merged)
        status = .succeeded("已读取 \(rows.count) 篇")
        if let first = rows.first, let match = merged.first(where: {
            guard let paper = $0.paper else { return false }
            return paper.seriesID == first.seriesID ||
                (paper.number.caseInsensitiveCompare(first.number) == .orderedSame &&
                 SubmissionIndex.titleKey(paper.title) == SubmissionIndex.titleKey(first.title))
        }) {
            didImport.send(match)
        }
    }

    // Retain the old author-list workflow only for already saved journal records.
    func recheck(_ entry: ElsevierEntry) {
        if let form { form.show(); return }
        guard !refreshing, !entry.automatic else { lookup?.show(); return }
        let url = entry.trackingURL
        guard ElsevierLinks.destination(url.absoluteString) == url else { return }
        if url.host == ElsevierLinks.china { showQuery(entry); return }
        guard url.host == ElsevierLinks.manager else { return }
        refreshing = true
        let previous = status
        status = .running("请在期刊作者列表中点「读取投稿」")
        lookup = ElsevierLookup(entry:url, receive:{ [weak self] address, rows in
            guard let self else { throw SubmissionReadError("窗口已关闭") }
            try importPapers(rows, from: address)
        }, closed:{ [weak self] imported in
            self?.lookup = nil
            self?.refreshing = false
            if !imported { self?.status = previous }
        })
        lookup?.show()
    }

    // Only replace a matching revision. A manual read must not disable a working email tracker.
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
                let keep=same && next[i].automatic && address.host != ElsevierLinks.hub
                let keepJournal=same && (next[i].automatic || address.host != ElsevierLinks.hub)
                let p=ElsevierPaper(title:row.title,status:row.status,number:same ? old.number : row.number,
                    publication:keepJournal ? old.publication : row.publication,firstAuthor:row.firstAuthor ?? old.firstAuthor,
                    correspondingAuthor:row.correspondingAuthor ?? old.correspondingAuthor,submittedOn:row.submittedOn ?? old.submittedOn,
                    reviewsCompleted:row.reviewsCompleted,reviewsAccepted:row.reviewsAccepted,reviewsInvited:row.reviewsInvited,
                    lastReviewActivity:row.lastReviewActivity)
                let link=keep ? next[i].trackingURL : address
                for slot in matches.reversed() { next.remove(at:slot) }
                next.append(ElsevierEntry(trackingURL:link,paper:p,updatedAt:Date()))
            } else {
                next.append(ElsevierEntry(trackingURL:address,paper:row,updatedAt:Date()))
            }
        }
        return next
    }

    func removeSubmission(_ id: String, mode: SubmissionRemoval) throws -> Bool {
        guard let i = savedEntries.firstIndex(where: { $0.temporarilyRemoved != true && $0.paper?.attemptID == id }),
              let paper = savedEntries[i].paper else { return false }
        guard !busy else { throw SubmissionReadError("Elsevier 正在查询，请完成或取消后重试。") }
        var next = savedEntries
        if mode == .temporary && next[i].automatic {
            // Keep the link eligible for refresh. Failed reads must not unhide it.
            next[i].temporarilyRemoved = true
        } else {
            next.remove(at: i)
        }
        try save(next)
        if mode == .permanent { blocks.block(paper.removalID) }
        if case .succeeded = status { status = .succeeded() }
        return true
    }

    func remove(_ entry: ElsevierEntry) {
        guard !busy else { return }
        let alert = NSAlert()
        alert.messageText = "从组件移除这篇稿件？"
        alert.informativeText = entry.paper?.title ?? "尚未读取的 Elsevier 追踪链接"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try save(savedEntries.filter { $0.id != entry.id })
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private(set) var clock=SubmissionClock()
    var hasAutomatic:Bool {savedEntries.contains(where:\.automatic)}
    func refresh(manual:Bool=false) {
        guard !busy else { return }
        let urls=savedEntries.filter(\.automatic).map(\.trackingURL)
        if manual && urls.isEmpty, let first=sortedEntries.first {recheck(first);return}
        refresh(urls:urls)
    }

    private func refresh(urls: [URL]) {
        guard !refreshing, !urls.isEmpty else { return }
        guard Date()>=retryAt else {status = .failed("Elsevier 暂时限流，请稍后再试");return}
        clock.started()
        refreshing = true
        status = .running("正在读取 Elsevier 追踪链接…")
        Task {
            defer { refreshing = false; browser.stopLoading() }
            do {
                guard let scriptURL = Bundle.main.url(forResource: "ElsevierPortal", withExtension: "js") else {
                    throw SubmissionReadError("找不到 Elsevier 追踪读取脚本")
                }
                let script = try String(contentsOf: scriptURL, encoding: .utf8)
                var failures: [String] = []
                var completed = 0
                for (index, url) in urls.enumerated() {
                    if Date()<retryAt {break}
                    guard let current = savedEntries.first(where: { $0.trackingURL == url }) else { continue }
                    status = .running("正在读取 \(index + 1)/\(urls.count)…")
                    do {
                        let paper = try await read(url, script: script)
                        if let old=current.paper, old.seriesID != paper.seriesID || old.revision > paper.revision {
                            throw SubmissionReadError("官网稿件与上次记录不一致，已保留原记录")
                        }
                        guard !blocks.contains(paper.removalID) else {
                            try save(savedEntries.filter { $0.trackingURL != url })
                            continue
                        }
                        let next=Self.combining(savedEntries.filter{$0.trackingURL != url},rows:[paper],from:url)
                        try save(next)
                        completed += 1
                    } catch {
                        let message = error.localizedDescription
                        if message.contains("限流") {limited(until:nil)}
                        var next = savedEntries
                        if let row = next.firstIndex(where: { $0.id == current.id }) {
                            next[row].error = message
                            try save(next)
                        }
                        failures.append((current.paper?.number ?? "追踪链接 \(index + 1)") + " · " + message)
                    }
                }
                if failures.isEmpty { status = .succeeded("已读取 \(completed) 篇") }
                else if completed > 0 { status = .partial(failures.joined(separator: "；")) }
                else { status = .failed(failures.joined(separator: "；")) }
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    private func read(_ url: URL, script: String) async throws -> ElsevierPaper {
        navigation.load(url, in: browser)
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let failure = navigation.failure { throw failure }
            if let current = browser.url, ElsevierLinks.hubID(current.absoluteString) == ElsevierLinks.hubID(url.absoluteString), !browser.isLoading,
               let json = try? await browser.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String, !json.isEmpty, current==browser.url, !browser.isLoading {
                let response = try JSONDecoder().decode(ElsevierReadResult.self, from: Data(json.utf8))
                if let error = response.error { throw SubmissionReadError(error) }
                if let paper = response.paper { return paper }
            }
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        throw SubmissionReadError("未读到 Elsevier 稿件详情，请核对追踪链接是否可打开")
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
        // Manual lookups and automatic trackers share one committed, visible list.
        let before=papers.map(\.alertRow)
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
    init(entry:URL,receive:@escaping (URL,[ElsevierPaper]) throws -> Void,closed:@escaping (Bool)->Void){
        self.entry=entry; self.receive=receive; self.closed=closed
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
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
