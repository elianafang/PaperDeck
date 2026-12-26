import AppKit
import SwiftUI
import WebKit

struct ElsevierPaper: Codable {
    let title, status, number, publication: String
    let firstAuthor, correspondingAuthor, submittedOn: String?
    let reviewsCompleted, reviewsAccepted, reviewsInvited, lastReviewActivity: String?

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
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.date(from: date)
    }
}

struct ElsevierEntry: Codable, Identifiable {
    let trackingURL: URL
    var paper: ElsevierPaper?
    var updatedAt: Date?
    var error: String?
    var id: URL { trackingURL }
}

private struct ElsevierReadResult: Decodable {
    let paper: ElsevierPaper?
    let error: String?
}

@MainActor
final class ElsevierStore: NSObject, ObservableObject {
    @Published private(set) var entries: [ElsevierEntry] = []
    @Published private(set) var refreshing = false
    @Published private(set) var status = SubmissionRefreshStatus.idle
    private let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PaperDeck/elsevier.json")
    private lazy var browser: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 720), configuration: configuration)
        view.navigationDelegate = navigation
        return view
    }()
    private let navigation = SubmissionNavigation()

    override init() {
        super.init()
        if let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode([ElsevierEntry].self, from: data) {
            entries = saved.filter { Self.trackingURL(from: $0.trackingURL.absoluteString) == $0.trackingURL }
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

    static func trackingURL(from text: String) -> URL? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", parts.host == "track.authorhub.elsevier.com",
              parts.port == nil, parts.user == nil, parts.password == nil,
              parts.path.isEmpty || parts.path == "/",
              let value = parts.queryItems?.first(where: { $0.name == "uuid" })?.value,
              let uuid = UUID(uuidString: value) else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = "track.authorhub.elsevier.com"
        url.path = "/"
        url.queryItems = [URLQueryItem(name: "uuid", value: uuid.uuidString.lowercased())]
        return url.url
    }

    func addTrackingLink() {
        guard !refreshing else { return }
        let alert = NSAlert()
        alert.messageText = "添加 Elsevier 投稿"
        alert.informativeText = "粘贴投稿或审稿通知邮件中的 Track your submission 链接。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
        field.placeholderString = "https://track.authorhub.elsevier.com/?uuid=…"
        alert.accessoryView = field
        alert.addButton(withTitle: "添加并刷新")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let url = Self.trackingURL(from: field.stringValue) else {
            let invalid = NSAlert()
            invalid.messageText = "无法识别 Elsevier 追踪链接"
            invalid.informativeText = "请粘贴完整的 Track your submission 链接（含 uuid）。"
            invalid.addButton(withTitle: "好")
            invalid.runModal()
            return
        }
        do {
            if !entries.contains(where: { $0.trackingURL == url }) {
                try save(entries + [ElsevierEntry(trackingURL: url)])
            }
            refresh(urls: [url])
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func remove(_ entry: ElsevierEntry) {
        guard !refreshing else { return }
        let alert = NSAlert()
        alert.messageText = "从组件移除这篇稿件？"
        alert.informativeText = entry.paper?.title ?? "尚未读取的 Elsevier 追踪链接"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try save(entries.filter { $0.id != entry.id })
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private(set) var clock=SubmissionClock()
    func refresh() { refresh(urls: entries.map(\.trackingURL)) }

    private func refresh(urls: [URL]) {
        guard !refreshing, !urls.isEmpty else { return }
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
                    guard let current = entries.first(where: { $0.trackingURL == url }) else { continue }
                    status = .running("正在读取 \(index + 1)/\(urls.count)…")
                    do {
                        let paper = try await read(url, script: script)
                        var next = entries.filter { $0.trackingURL != url }
                        let same = next.filter { $0.paper?.seriesID == paper.seriesID }
                        if !same.contains(where: { ($0.paper?.revision ?? 0) > paper.revision }) {
                            next.removeAll { $0.paper?.seriesID == paper.seriesID }
                            next.append(ElsevierEntry(trackingURL: url, paper: paper, updatedAt: Date()))
                        }
                        try save(next)
                        if let previous=current.paper, previous.seriesID==paper.seriesID,
                           next.contains(where:{$0.trackingURL==url}) {
                            SubmissionAlerts.shared.report("Elsevier",before:[.init(number:previous.number,status:previous.status)],
                                after:[.init(number:paper.number,status:paper.status)])
                        }
                        completed += 1
                    } catch {
                        let message = error.localizedDescription
                        var next = entries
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
            if let current = browser.url, Self.trackingURL(from: current.absoluteString) == url, !browser.isLoading,
               let json = try? await browser.evaluateJavaScript(script) as? String, !json.isEmpty {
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
        entries = next
    }
}
