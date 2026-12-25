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
}

enum SubmissionRefreshStatus {
    case idle
    case retryReady
    case running(String)
    case succeeded(String? = nil)
    case partial(String)
    case failed(String)
    case cancelled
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
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
final class SubmissionNavigation: NSObject, WKNavigationDelegate {
    var onLimit: ((String?) -> Void)?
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
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
            if http.statusCode == 503 {
                unavailableURL = http.url
                failure = SubmissionReadError("官网服务暂不可用（HTTP 503），请稍后刷新")
                decisionHandler(.allow)
                return
            }
            if http.statusCode == 429 { onLimit?(http.value(forHTTPHeaderField:"Retry-After")) }
            failure = SubmissionReadError("网站返回 HTTP \(http.statusCode)")
        }
        decisionHandler(.allow)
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
