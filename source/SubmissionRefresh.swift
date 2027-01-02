import Foundation
import WebKit

// Wall time lets one overdue refresh run after sleep, without replaying missed hours.
struct SubmissionClock {
    static let preference="hourlySubmissionRefresh"
    static func enabled(_ defaults:UserDefaults = .standard) -> Bool {
        defaults.object(forKey:preference) as? Bool ?? true
    }
    private var last:Date
    init(now:Date = Date()) { last=now }
    mutating func started(at now:Date = Date()) { last=now }
    func due(at now:Date = Date()) -> Bool {
        let elapsed=now.timeIntervalSince(last)
        return elapsed >= 3600 || elapsed < 0
    }

    enum Background { case hourly, retry }
    func background(at now: Date, pending: SubmissionRetry?) -> Background? {
        if let pending, now < pending.earliest { return nil }
        if due(at:now) { return .hourly }
        return pending == nil ? nil : .retry
    }
}

enum SubmissionRefreshStatus {
    case idle
    case retryReady
    case running(String)
    case succeeded(String? = nil)
    case partial(String)
    case failed(String)
    case cancelled

    var failureMessage: String? {
        switch self {
        case .failed(let text), .partial(let text): return text
        default: return nil
        }
    }

    var issue: SubmissionIssue? { failureMessage.map(SubmissionIssue.classify) }
}

// The footer, account picker and scheduler must agree even when a console
// prefixes an error with its name or combines several failures.
enum SubmissionIssue: Int {
    case verification, signIn, limited, service, network, other

    static func classify(_ text: String) -> Self {
        func contains(_ fragments: [String]) -> Bool { fragments.contains { text.contains($0) } }
        if contains(["安全验证","完成验证","需要验证","需验证","完成 OpenReview 验证","验证超时"]) { return .verification }
        if contains(["会话已过期","会话已失效","手动登录","请先登录","请登录后","需要登录","重新登录",
                     "拒绝登录","完成登录","在官网登录","继续登录","已暂停自动提交","恢复自动登录",
                     "仍停留在登录表单","HTTP 401"]) { return .signIn }
        if contains(["限流","HTTP 429"]) { return .limited }
        if contains(["HTTP 403","拒绝访问","无法建立安全连接","写入本机"]) { return .other }
        if text.range(of: #"\bHTTP (?:500|502|503|504|52[0-4])\b"#, options: .regularExpression) != nil {
            return .service
        }
        if contains(["网络未连接","连接网站超时","无法解析网站域名","无法连接网站","网络连接中断",
                     "官方接口连接超时或中断","页面仍在加载，已超过等待时间","查询超时，请稍后再试","HTTP 408"]) {
            return .network
        }
        return .other
    }
}

// In-memory only. The existing wake/minute scheduler consumes one due retry
// per account (or per saved Elsevier result), never a backlog after sleep.
struct SubmissionRetry {
    static let delays: [TimeInterval] = [60, 180, 600]
    let number: Int
    let earliest: Date

    init?(_ status: SubmissionRefreshStatus, previous: Self?, now: Date, notBefore: Date? = nil) {
        guard let issue = status.issue, issue == .service || issue == .network else { return nil }
        let index = previous?.number ?? 0
        guard Self.delays.indices.contains(index) else { return nil }
        number = index + 1
        earliest = max(now.addingTimeInterval(Self.delays[index]), notBefore ?? .distantPast)
    }

    var hint: String {
        let time = SubmissionUpdateTime.format(earliest).suffix(8)
        return "后台重试 \(number)/\(Self.delays.count) · 北京时间 \(time) 后"
    }
}

enum SubmissionUpdateTime {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func format(_ date: Date) -> String {
        formatter.string(from: date)
    }

    static func recorded(_ value: String) -> String {
        switch value.count {
        case 10: return value + "（仅记录日期）"
        case 16: return value + "（精确到分钟）"
        default: return value
        }
    }
}

struct SubmissionReadError: LocalizedError {
    let message: String
    let retryAfter: Date?
    init(_ message: String, retryAfter: Date? = nil) {
        self.message = message
        self.retryAfter = retryAfter
    }
    var errorDescription: String? { message }
}

@MainActor
final class SubmissionNavigation: NSObject, WKNavigationDelegate {
    var onLimit: ((String?) -> Void)?
    var onFinish: ((URL) -> Void)?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if navigation === current, failure == nil, let url=webView.url { onFinish?(url) }
    }
    var interactiveSignIn: ((URL) -> Bool)?
    var allowedMainURL: ((URL) -> Bool)?
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let allowedMainURL, action.targetFrame?.isMainFrame != false,
           let url = action.request.url, !allowedMainURL(url) {
            failure = SubmissionReadError("未支持的跳转站点 · " + (url.host ?? "未知"))
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private var current: WKNavigation?
    private(set) var failure: SubmissionReadError?
    private(set) var unavailableURL: URL?

    func load(_ url: URL, in browser: WKWebView) {
        failure = nil
        unavailableURL = nil
        current = browser.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        current = navigation
        failure = nil
        unavailableURL = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        capture(error, from: navigation)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        capture(error, from: navigation)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse { received(http) }
        decisionHandler(.allow)
    }

    func received(_ http: HTTPURLResponse) {
        guard http.statusCode >= 400 else { return }
        // An interactive identity provider may serve a verification document with HTTP 403.
        if http.statusCode == 403, let url=http.url, interactiveSignIn?(url) == true { return }
        let header = http.value(forHTTPHeaderField:"Retry-After")
        if http.statusCode == 429 { onLimit?(header) }
        if http.statusCode == 503 { unavailableURL = http.url }
        let message = http.statusCode == 503 ? "官网服务暂不可用（HTTP 503）" : "网站返回 HTTP \(http.statusCode)"
        failure = SubmissionReadError(message, retryAfter:PortalLogin.retryDate(header, now:Date()))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failure = SubmissionReadError("网页进程已中断")
    }

    static func reason(for code: URLError.Code) -> String {
        switch code {
        case .notConnectedToInternet: return "网络未连接"
        case .timedOut: return "连接网站超时"
        case .cannotFindHost, .dnsLookupFailed: return "无法解析网站域名"
        case .cannotConnectToHost: return "无法连接网站"
        case .networkConnectionLost: return "网络连接中断"
        case .secureConnectionFailed, .serverCertificateUntrusted: return "无法建立安全连接"
        default: return "网页加载失败（\(code.rawValue)）"
        }
    }

    private func capture(_ error: Error, from navigation: WKNavigation?) {
        guard failure == nil, let navigation, navigation === current else { return }
        let error = error as NSError
        if error.domain == NSURLErrorDomain {
            let code = URLError.Code(rawValue: error.code)
            if code != .cancelled { failure = SubmissionReadError(Self.reason(for: code)) }
        } else {
            failure = SubmissionReadError("网页加载失败（\(error.code)）")
        }
    }
}

import UserNotifications
import AppKit
import CryptoKit

// Keep counts as reported. In particular, "2+" is not an exact count of two.
struct ReviewCounts {
    var reports: Int?
    var invited, accepted, completed: String?

    private static func count(_ raw:String?) -> String? {
        guard let raw else { return nil }
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let plus=text.hasSuffix("+")
        let digits=plus ? String(text.dropLast()).trimmingCharacters(in:.whitespaces) : text
        guard !digits.isEmpty, digits.allSatisfy({$0.isASCII && $0.isNumber}), let n=Int(digits) else {return nil}
        return String(n) + (plus ? "+" : "")
    }

    func changes(since old:Self) -> [String] {
        var parts=[String]()
        if let a=old.reports, let b=reports, a>=0, b>=0, a != b {
            parts.append("已提交评审 \(a) → \(b) 份")
        }
        for (label,from,to) in [("邀请审稿",old.invited,invited),("接受审稿",old.accepted,accepted),
                               ("完成审稿",old.completed,completed)] {
            if let a=Self.count(from), let b=Self.count(to), a != b {
                parts.append("\(label) \(a) → \(b)")
            }
        }
        return parts
    }
}

struct SubmissionNotice {
    let message:String
    var added=false
    var reviewCountChanged=false
    var statusOrScoreChanged=false
    var attemptID:String?

    static func content(_ platform:String, changes:[Self]) -> UNMutableNotificationContent? {
        guard !changes.isEmpty else {return nil}
        let content=UNMutableNotificationContent()
        content.title=platform + (changes.count==1 ? " · 投稿进展" : " · \(changes.count) 篇稿件有更新")
        if changes.count<=2 {
            content.body=changes.map(\.message).joined(separator:"\n")
        } else {
            var parts=[String]()
            let counts=[("新增投稿", changes.filter(\.added).count),
                        ("审稿进度变化", changes.filter(\.reviewCountChanged).count),
                        ("状态或评分变化", changes.filter(\.statusOrScoreChanged).count)]
            for (kind,n) in counts where n>0 { parts.append("\(kind) \(n) 篇") }
            content.body=parts.joined(separator:" · ")
        }
        content.sound = .default
        content.threadIdentifier="paperdeck-submission"
        return content
    }
}

// Compare committed snapshots only. Never put titles, accounts or links on the lock screen.
struct SubmissionChange {
    let number: String
    let status: String
    var scores: [String] = []
    var attemptID: String? = nil
    var reviews = ReviewCounts()
    var announceNew = true
    var restoreID: String? = nil
    private var identity: String { attemptID ?? number }
    fileprivate var recoveryKey: String { restoreID ?? identity }
    private var normalized: String {
        status.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func differences(_ before:[Self], _ after:[Self], hasBaseline:Bool? = nil,
                            returning:(Self)->Bool = {_ in false}) -> [SubmissionNotice] {
        let previous = Dictionary(before.map{($0.identity,$0)},uniquingKeysWith:{a,_ in a})
        var seen = Set<String>()
        return after.compactMap { item in
            guard !item.number.isEmpty, !item.normalized.isEmpty,
                  seen.insert(item.identity).inserted else {return nil}
            let id = item.number.hasPrefix("pending:") ? "待分配稿号" : String(item.number.prefix(36))
            guard let old=previous[item.identity] else {
                guard hasBaseline ?? !before.isEmpty, item.announceNew, !returning(item) else {return nil}
                return SubmissionNotice(message:"新增投稿 · " + id + " · " + String(item.status.prefix(50)), added:true,attemptID:item.identity)
            }
            var parts=[String]()
            if item.normalized != old.normalized {
                parts.append(String(old.status.prefix(50)) + " → " + String(item.status.prefix(50)))
            }
            var reviewChanges=[String]()
            // A new revision starts its own review round.
            if item.number.caseInsensitiveCompare(old.number) == .orderedSame {
                reviewChanges=item.reviews.changes(since:old.reviews)
                if item.scores.enumerated().contains(where: { i,score in
                    !score.isEmpty && score != "—" && (i >= old.scores.count || score != old.scores[i])
                }) { parts.append("评审分数已更新") }
            }
            guard !parts.isEmpty || !reviewChanges.isEmpty else {return nil}
            return SubmissionNotice(message:([id]+reviewChanges+parts).joined(separator:" · "),
                                    reviewCountChanged:!reviewChanges.isEmpty, statusOrScoreChanged:!parts.isEmpty,attemptID:item.identity)
        }
    }
}

// Record only missing IDs, never names, titles or tracking links. A missing row
// can return after a temporary removal or partial dashboard response, even after restart.
final class SubmissionAlertHistory {
    // Only share this in-memory set for the life of a single refresh round.
    @MainActor final class Round {
        private var seen=[String:Set<String>]()
        func unique(_ changes:[SubmissionNotice])->[SubmissionNotice] {
            changes.filter { notice in
                guard let id=notice.attemptID else {return true}
                return seen[id,default:[]].insert(notice.message).inserted
            }
        }
    }
    @MainActor var round:Round?

    private let defaults:UserDefaults
    private static let key="missingSubmissionFingerprints.v1"
    init(_ defaults:UserDefaults) { self.defaults=defaults }

    private func fingerprint(_ value:String) -> String {
        Data(SHA256.hash(data:Data(value.utf8))).base64EncodedString()
    }

    func changes(before:[SubmissionChange], after:[SubmissionChange], hasBaseline:Bool,
                 notify:Bool=true) -> [SubmissionNotice] {
        let current=Set(after.map(\.recoveryKey))
        let missing=Set(before.map(\.recoveryKey)).subtracting(current)
        let prior=Set(defaults.stringArray(forKey:Self.key) ?? [])
        var pending=prior
        if !prior.isEmpty { pending.subtract(current.map(fingerprint)) }
        pending.formUnion(missing.map(fingerprint))
        if pending != prior { defaults.set(Array(pending),forKey:Self.key) }
        guard notify else { return [] }
        return SubmissionChange.differences(before,after,hasBaseline:hasBaseline) {
            !prior.isEmpty && prior.contains(fingerprint($0.recoveryKey))
        }
    }

    @MainActor func report(_ platform:String, before:[SubmissionChange], after:[SubmissionChange],
                           hasBaseline:Bool, notify:Bool=true) {
        let messages=changes(before:before,after:after,hasBaseline:hasBaseline,
                            notify:notify && defaults.bool(forKey:SubmissionAlerts.key))
        let fresh=round?.unique(messages) ?? messages
        if !fresh.isEmpty { SubmissionAlerts.shared.report(platform,changes:fresh) }
    }
}

@MainActor final class SubmissionAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SubmissionAlerts()
    static let key = "submissionStatusAlerts"
    static var enabled:Bool { UserDefaults.standard.bool(forKey:key) }
    func start() {
        UNUserNotificationCenter.current().delegate = self
        if Self.enabled { requestAccess(onSave:false) }
    }
    func requestAccess(onSave:Bool) {
        Task {
            let center=UNUserNotificationCenter.current()
            let initial = await center.notificationSettings().authorizationStatus
            if initial == .notDetermined {
                _ = try? await center.requestAuthorization(options:[.alert,.sound])
            }
            let permission = await center.notificationSettings().authorizationStatus
            let granted = permission == .authorized || permission == .provisional
            UserDefaults.standard.set(granted,forKey:"submissionAlertsPermissionGranted")
            if !granted && Self.enabled && onSave {
                let alert=NSAlert()
                alert.messageText="PaperDeck 暂时无法显示通知"
                alert.informativeText="请在「系统设置 → 通知 → PaperDeck」允许通知。"
                alert.runModal()
            }
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,
        willPresent notification:UNNotification,
        withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        completionHandler([.banner,.sound,.list])
    }
    fileprivate func report(_ platform:String, changes:[SubmissionNotice]) {
        guard Self.enabled, let content=SubmissionNotice.content(platform,changes:changes) else {return}
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString,content:content,trigger:nil)) { error in
            if error != nil { NSLog("PaperDeck: notification unavailable") }
        }
    }
}
