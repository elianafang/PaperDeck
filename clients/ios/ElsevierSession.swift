import UIKit
import WebKit
import UserNotifications

/// A separate WebView with no message handlers. Keep it mounted when a human challenge appears.
@MainActor
final class ElsevierSession: NSObject, WKNavigationDelegate, UNUserNotificationCenterDelegate {
    private weak var parent: UIViewController?
    private weak var home: WKWebView?
    private let dashboard: URL
    private let script: String
    private let store = WKWebsiteDataStore.nonPersistent()
    private var remote: WKWebView?
    private var panel: UIStackView?
    private var ticket: String?
    private var visible = false

    init(parent: UIViewController, home: WKWebView, resources: URL) {
        self.parent = parent
        self.home = home
        dashboard = resources.appendingPathComponent("ui/index.html").standardizedFileURL
        script = (try? String(contentsOf: resources.appendingPathComponent("elsevier-step.js"), encoding: .utf8)) ?? ""
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    private func deliver(_ key: String, _ raw: String) {
        guard let home, home.url?.standardizedFileURL == dashboard else { return }
        home.callAsyncJavaScript("window.elsevierEvent(ticket, raw)", arguments: ["ticket": key, "raw": raw],
                                 in: nil, in: .page, completionHandler: nil)
    }

    private func event(_ key: String, _ kind: String, retry: String? = nil) {
        let data = try? JSONSerialization.data(withJSONObject: ["kind": kind, "seconds": retry ?? ""])
        if let data { deliver(key, String(decoding: data, as: UTF8.self)) }
    }

    func stop() {
        ticket = nil
        visible = false
        remote?.navigationDelegate = nil
        remote?.stopLoading()
        remote = nil
        panel?.removeFromSuperview()
        panel = nil
    }

    @objc private func cancel() {
        guard let key = ticket else { return }
        stop()
        event(key, "cancel")
    }

    func pause() { if !visible { cancel() } }

    func command(_ cmd: [String: Any], available: Bool) {
        guard let op = cmd["action"] as? String, let key = cmd["ticket"] as? String,
              let body = cmd["payload"] as? String else { return }
        if op == "terms" || op == "privacy" {
            let page = op == "terms" ? "elsevier.com-terms-and-conditions-chinese" : "privacy-policy-zh-cn"
            if let url = URL(string: "https://www.elsevier.cn/legal/" + page) { UIApplication.shared.open(url) }
            return
        }
        if op == "permission" || op == "notify" {
            Task { await alert(op, body) }
            return
        }
        guard key.count == 32, key.allSatisfy({ $0.isHexDigit }) else { return }
        if op == "open" {
            guard available, remote == nil, let view = parent?.view,
                  view.window?.windowScene?.activationState == .foregroundActive else { event(key, "cancel"); return }
            guard !script.isEmpty, let target = body.isEmpty ? ElsevierLinks.query : ElsevierLinks.chinaURL(body)
            else { event(key, "error"); return }
            open(key, target, view)
            return
        }
        guard key == ticket, let web = remote else { return }
        switch op {
        case "stop": stop()
        case "show":
            guard available, let panel, panel.window?.windowScene?.activationState == .foregroundActive else { cancel(); return }
            visible = true
            panel.superview?.bringSubviewToFront(panel)
            panel.alpha = 1
            panel.isUserInteractionEnabled = true
            panel.accessibilityViewIsModal = true
        case "poll":
            guard !web.isLoading, trusted(web.url),
                  let input = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
            else { event(key, "waiting"); return }
            web.callAsyncJavaScript("return (" + script + ")(input)", arguments: ["input": input],
                                    in: nil, in: .defaultClient) { [weak self] result in
                guard let self, key == self.ticket else { return }
                if case .success(let raw as String) = result { self.deliver(key, raw) }
                else { self.event(key, "waiting") }
            }
        default: break
        }
    }

    private func open(_ key: String, _ target: URL, _ view: UIView) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        let button = UIButton(type: .system)
        button.setTitle("取消验证 · webapps.elsevier.cn", for: .normal)
        button.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        let container = UIStackView(arrangedSubviews: [button, web])
        container.axis = .vertical
        container.alpha = 0
        container.isUserInteractionEnabled = false
        container.backgroundColor = .systemBackground
        container.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(container)
        let area = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: area.topAnchor),
            container.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            button.heightAnchor.constraint(equalToConstant: 48)
        ])
        ticket = key
        remote = web
        panel = container
        #if PAPERDECK_TEST_FIXTURE
        web.loadHTMLString(ElsevierFixture.html(target), baseURL: target)
        #else
        web.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData))
        #endif
        event(key, "opened")
    }

    private func trusted(_ url: URL?) -> Bool {
        guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return ElsevierLinks.secure(c) && c.host == ElsevierLinks.china &&
            [ElsevierLinks.query.path, ElsevierLinks.statusPath].contains(c.percentEncodedPath)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard webView === remote, let frame = action.targetFrame else { decisionHandler(.cancel); return }
        if frame.isMainFrame && !trusted(action.request.url) {
            decisionHandler(.cancel)
            if let ticket { event(ticket, "blocked") }
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if webView === remote, response.isForMainFrame, let http = response.response as? HTTPURLResponse,
           let ticket, http.statusCode >= 400, http.statusCode != 403 {
            decisionHandler(.cancel)
            event(ticket, http.statusCode == 429 ? "limit" : "error", retry: http.value(forHTTPHeaderField: "Retry-After"))
        } else { decisionHandler(.allow) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === remote { cancel() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === remote, let ticket, (error as? URLError)?.code != .cancelled { event(ticket, "error") }
    }

    private func alert(_ op: String, _ body: String) async {
        let center = UNUserNotificationCenter.current()
        if op == "permission" {
            if (try? await center.requestAuthorization(options: [.alert, .sound])) != true { deliver("", "denied") }
            return
        }
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { deliver("", "denied"); return }
        let content = UNMutableNotificationContent()
        content.title = "PaperDeck · Elsevier"
        switch body {
        case "new": content.body = "发现新增投稿。"
        case "multiple": content.body = "多项投稿进展有变化。"
        case "reviews": content.body = "评审人数有变化，请查看最新进展。"
        default: content.body = "稿件状态有变化，请查看最新进展。"
        }
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
