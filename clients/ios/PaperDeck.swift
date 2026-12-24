import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = Scene.self
        return config
    }
}
final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = DeckController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class DeckController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let home = WKWebView()
    private let resources = Bundle.main.resourceURL!.appendingPathComponent("DeckAssets")
    private var portal: WKWebView?
    private var entry: URL?
    private var job: UUID?
    private lazy var read = UIBarButtonItem(title: "读取投稿", style: .done, target: self, action: #selector(refresh))
    private lazy var back = UIBarButtonItem(title: "返回列表", style: .plain, target: self, action: #selector(reloadList))
    private let stack = UIStackView()
    private let toolbar = UIToolbar()
    private let domain = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        stack.axis = .vertical
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let bounds = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo: bounds.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bounds.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: bounds.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bounds.trailingAnchor)])
        let close = UIBarButtonItem(title: "关闭", style: .plain, target: self, action: #selector(dismissSite))
        toolbar.items = [close, .flexibleSpace(), back, .flexibleSpace(), read]
        domain.font = .preferredFont(forTextStyle: .caption1)
        domain.textAlignment = .center
        domain.adjustsFontSizeToFitWidth = true
        for item in [toolbar, domain, home] as [UIView] { stack.addArrangedSubview(item) }
        toolbar.isHidden = true
        domain.isHidden = true
        home.navigationDelegate = self
        home.uiDelegate = self
        home.isOpaque = false
        let ui = resources.appendingPathComponent("ui")
        home.loadFileURL(ui.appendingPathComponent("index.html"), allowingReadAccessTo: ui)
    }
    private func open(_ command: URL) {
        guard portal == nil, command.scheme == "paperdeck", command.host == "connect" else { return }
        var link: String
        switch command.path {
        case "/openreview": link = "https://openreview.net/"
        case "/ieee": link = "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all"
        default:
            guard command.path.hasPrefix("/elsevier/"), let id = UUID(uuidString: command.lastPathComponent) else {return}
            link = "https://track.authorhub.elsevier.com/?uuid=" + id.uuidString.lowercased()
        }
        entry = URL(string: link)
        home.isHidden = true
        let site = WKWebView()
        site.navigationDelegate = self
        site.allowsBackForwardNavigationGestures = true
        toolbar.isHidden = false
        domain.isHidden = false
        stack.addArrangedSubview(site)
        portal = site
        reloadList()
    }
    @objc private func reloadList() {
        read.isEnabled = false
        if let entry { portal?.load(URLRequest(url: entry)) }
    }
    @objc private func dismissSite() {
        job = nil
        portal?.stopLoading()
        portal?.removeFromSuperview()
        portal = nil
        entry = nil
        toolbar.isHidden = true
        domain.isHidden = true
        home.isHidden = false
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let frame = action.targetFrame else {decisionHandler(.cancel);return}
        if webView === home {
            if url.isFileURL && url.lastPathComponent == "index.html" { decisionHandler(.allow);return }
            decisionHandler(.cancel)
            if frame.isMainFrame {
                if url.scheme == "paperdeck", url.host == "connect",
                   let page = ["/questions":"#questions","/feedback":"#feedback","/updates":"?platform=ios#platforms"][url.path],
                   let address = URL(string:"https://paperdeck-mac.vercel.app/"+page) {
                    UIApplication.shared.open(address)
                } else { open(url) }
            }
            return
        }
        guard webView === portal, url.scheme == "https", url.user == nil, url.port == nil || url.port == 443,
              let host = url.host else {decisionHandler(.cancel);return}
        let sso = entry?.host?.hasPrefix("ieee.") == true && ["ieee.org","researchexchange.com","scienceconnect.io"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
        guard !frame.isMainFrame || host == entry?.host || sso else {decisionHandler(.cancel);return}
        if frame.isMainFrame {
            domain.text = host
            job = nil
            read.title = "读取投稿"
            read.isEnabled = false
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === portal {read.isEnabled = webView.url?.host == entry?.host}
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "PaperDeck", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title:"取消", style:.cancel) {_ in completionHandler(false)})
        alert.addAction(UIAlertAction(title:"确认", style:.default) {_ in completionHandler(true)})
        present(alert,animated:true)
    }
    @objc private func refresh() {
        guard let js = try? String(contentsOf: resources.appendingPathComponent("reader.js"), encoding: .utf8) else {return}
        let token = UUID()
        job = token
        read.title = "读取中…"
        read.isEnabled = false
        poll(token, js.replacingOccurrences(of:"__RUN_ID__",with:token.uuidString), 90)
    }
    private func fail(_ text: String) {
        job = nil
        read.title = "读取投稿"
        read.isEnabled = true
        let alert = UIAlertController(title:"PaperDeck",message:text,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"好",style:.default))
        present(alert,animated:true)
    }
    private func poll(_ token: UUID, _ script: String, _ left: Int) {
        guard token == job, let site = portal, site.url?.host == entry?.host else { return }
        site.evaluateJavaScript(script) { [weak self] value, _ in
            guard let self, token == self.job else { return }
            guard let payload = value as? String, left > 0 else {
                self.fail("请检查登录状态及投稿页面。")
                return
            }
            if payload.isEmpty {
                DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in self?.poll(token,script,left-1) }
                return
            }
            if let object = try? JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any],
               let error = object["error"] as? String { self.fail(error);return }
            self.home.callAsyncJavaScript("window.receivePapers(payload)", arguments:["payload":payload],
                in:nil,contentWorld:.page,completionHandler:nil)
            self.dismissSite()
        }
    }
}
