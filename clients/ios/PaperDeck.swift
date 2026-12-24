import UIKit
import SwiftUI
import WidgetKit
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
    private var deck: DeckController? {window?.rootViewController as? DeckController}
    func sceneDidBecomeActive(_ scene:UIScene){deck?.activate()}
    func sceneDidEnterBackground(_ scene:UIScene){deck?.pause()}
    func scene(_ scene:UIScene, openURLContexts contexts:Set<UIOpenURLContext>){deck?.route(contexts.first?.url)}
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = DeckController()
        window.makeKeyAndVisible()
        self.window = window
        deck?.route(options.urlContexts.first?.url)
    }
}

final class DeckController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let store=Credentials()
    private var background:WKWebView?
    private var running:Task<Void,Never>?
    private var ready=false, importing=false
    private var request:WidgetRoute?
    private var ticker:Timer?
    private let defaults=UserDefaults.standard
    private var allowedHome:URL {resources.appendingPathComponent("ui/index.html").standardizedFileURL}
    func route(_ url:URL?){
        guard let url, let action=WidgetRoute(url:url) else {return}
        request=action
        if ready {activate()}
    }
    func activate(){
        guard ready,portal==nil,presentedViewController==nil,!importing,
              view.window?.windowScene?.activationState == .foregroundActive else {return}
        // A filter is local. It can open even while a foreground refresh is running.
        if let action=request, action != .refresh, action != .settings {
            request=nil
            home.callAsyncJavaScript("return window.showWidgetList(action)",
                arguments:["action":action.rawValue],in:nil,contentWorld:.page,completionHandler:nil)
        }
        guard running==nil else {return}
        importing=true
        Task {
            await clearSwitchedSessions()
            await consume()
            importing=false
            if request == .settings {request=nil;home.evaluateJavaScript("window.showSettings()");return}
            if request == .refresh {request=nil;start(true);return}
            if request != nil {activate();return}
            due()
        }
    }
    private func due(){
        let interval=defaults.object(forKey:"period") as? Int ?? 30
        if interval>0 && Date().timeIntervalSince(defaults.object(forKey:"lastRun") as? Date ?? .distantPast) >= Double(interval)*60 {start(false)}
    }
    private func accounts(_ resume:Bool=false){
        guard presentedViewController==nil, running==nil,portal==nil else {return}
        let oldLocked=store.locked
        let sheet=UIHostingController(rootView:AccountSheet(store:store,resume:resume){[weak self] sync in
            guard let self else {return}
            self.dismiss(animated:true){
                Task { @MainActor in
                    await self.clearSwitchedSessions()
                    if sync || (resume && oldLocked && !self.store.locked){self.start(true)}
                    else {self.home.evaluateJavaScript("notice('账号设置已关闭')")}
                }
            }
        })
        sheet.overrideUserInterfaceStyle = .dark
        present(sheet,animated:true)
    }
    private func clearSwitchedSessions() async {
        for name in [Portal.openReview,.ieee] where defaults.bool(forKey:"reset."+name.rawValue) {
            await resetSession(name)
            defaults.removeObject(forKey:"reset."+name.rawValue)
        }
    }
    private func resetSession(_ site:Portal) async {
        let db=WKWebsiteDataStore.default()
        let types=WKWebsiteDataStore.allWebsiteDataTypes()
        let hosts=site == .openReview ? ["openreview.net"]:["ieee.org","researchexchange.com","scienceconnect.io"]
        let records=await db.dataRecords(ofTypes:types).filter { record in
            hosts.contains {record.displayName==$0 || record.displayName.hasSuffix("."+$0)}
        }
        if !records.isEmpty {await db.removeData(ofTypes:types,for:records)}
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
        guard message.webView === home,message.frameInfo.isMainFrame,home.url?.standardizedFileURL==allowedHome,
              let command=message.body as? [String:Any],let cmd=command["cmd"] as? String else {return}
        switch cmd{
        case "accounts":accounts()
        case "refresh":start(true)
        case "summary":
            guard let data=try? JSONSerialization.data(withJSONObject:command["value"] ?? [:]),
                  let digest=try? JSONDecoder().decode(Digest.self,from:data),digest != Shared.snapshot else {return}
            do {try Shared.publish(digest);WidgetCenter.shared.reloadTimelines(ofKind:Digest.kind)}
            catch {home.evaluateJavaScript("notice('未能更新小组件，请检查 App Group 配置')")}
        default:break
        }
    }
    private func deliver(_ source:String,_ payload:String,_ time:Double,_ origin:String) async->Bool {
        guard (try? Shared.validate(Data(payload.utf8),source:source)) != nil else {return false}
        let saved=try? await home.callAsyncJavaScript("return window.mergeDelivery(source,payload,time,origin)",
            arguments:["source":source,"payload":payload,"time":time,"origin":origin],in:nil,contentWorld:.page)
        return (saved as? Bool)==true
    }
    private func consume() async {
        for file in Shared.incoming(){
            guard let bytes=try? Data(contentsOf:file),
                  let entry=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                  let name=entry["source"] as? String,let payload=entry["payload"] as? String,
                  let time=entry["time"] as? Double,await deliver(name,payload,time,"Safari 导入") else {continue}
            try? FileManager.default.removeItem(at:file)
            WidgetCenter.shared.reloadTimelines(ofKind:Digest.kind)
        }
    }
    func pause(){
        running?.cancel()
        background?.stopLoading()
    }
    private func start(_ manual:Bool){
        guard ready,running==nil,portal==nil,presentedViewController==nil,!store.busy,
              view.window?.windowScene?.activationState == .foregroundActive else {return}
        if store.locked {if manual {accounts(true)};return}
        let targets:[(Portal,AccountSecret?)]=[(.openReview,store.list.review),(.ieee,store.list.ieee)]
        let selected=targets.filter { name,secret in
            secret != nil || defaults.bool(forKey:"connected."+name.rawValue)
        }
        let trackEnabled=manual || (defaults.object(forKey:"auto.Elsevier") as? Bool ?? true)
        let trackers=trackEnabled ? store.list.trackers ?? [] : []
        guard !selected.isEmpty || !trackers.isEmpty else {if manual {accounts()};return}
        defaults.set(Date(),forKey:"lastRun")
        home.evaluateJavaScript("window.busySync(true)")
        running=Task {
            defer {
                background?.removeFromSuperview();background=nil;running=nil
                home.evaluateJavaScript("window.busySync(false)")
            }
            for (source,secret) in selected {
                guard !Task.isCancelled else {return}
                let name=source.rawValue
                let allow=defaults.object(forKey:"auto."+name) as? Bool ?? true
                if !manual && (defaults.bool(forKey:"paused."+name) || !allow){continue}
                let web=WKWebView(frame:view.bounds)
                web.isUserInteractionEnabled=false;web.accessibilityElementsHidden=true
                view.insertSubview(web,belowSubview:stack)
                background=web
                defer {web.removeFromSuperview();background=nil}
                do {
                    let run=PortalRun(source,assets:resources)
                    let raw=try await run.run(in:web,account:allow ? secret:nil)
                    try Task.checkCancellation()
                    guard await deliver(name,raw,Date().timeIntervalSince1970*1000,run.attempted ? "自动登录":"已刷新")
                    else {throw SubmissionReadError("保存失败，已保留原记录")}
                }catch {
                    if Task.isCancelled {return}
                    let msg=(error as? SubmissionReadError)?.message ?? "读取失败，请稍后重试"
                    _ = try? await home.callAsyncJavaScript("window.updateSource(name,msg,false,0)",
                        arguments:["name":name,"msg":msg],in:nil,contentWorld:.page)
                }
            }
            if !trackers.isEmpty && !Task.isCancelled {await updateTrackers(trackers)}
        }
    }

    private func updateTrackers(_ ids:[UUID]) async {
        var rows=[[String:Any]]()
        var failure=""
        for id in ids {
            if Task.isCancelled {return}
            if TrackerRun.limited(){failure="官网限流，稍后重试";break}
            let config=WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let web=WKWebView(frame:view.bounds,configuration:config)
            web.isUserInteractionEnabled=false
            web.accessibilityElementsHidden=true
            view.insertSubview(web,belowSubview:stack)
            background=web
            defer {web.removeFromSuperview();background=nil}
            do {
                let run=TrackerRun(id:id)
                rows.append(try await run.read(in:web,assets:resources))
            }catch {
                if Task.isCancelled {return}
                failure=(error as? SubmissionReadError)?.message ?? "无法读取追踪页"
            }
        }
        if Task.isCancelled {return}
        var count=0
        if !rows.isEmpty,let bytes=try? JSONSerialization.data(withJSONObject:["rows":rows]),
           let payload=String(data:bytes,encoding:.utf8),
           await deliver("Elsevier",payload,Date().timeIntervalSince1970*1000,"已刷新") {
            count=rows.count
        } else if !rows.isEmpty {failure="本机保存失败"}
        guard count<ids.count else {return}
        let message="已更新 "+String(count)+"/"+String(ids.count)+" · "+failure
        _ = try? await home.callAsyncJavaScript("window.updateSource('Elsevier',message,false,0)",
            arguments:["message":message],in:nil,contentWorld:.page)
    }

    private let home = WKWebView()
    private let resources = Bundle.main.resourceURL!.appendingPathComponent("DeckAssets")
    private var portal: WKWebView?
    private var entry: URL?
    private var job: UUID?
    private var waiting: UUID?
    private var autoReadStarted = false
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
        home.configuration.userContentController.add(self,name:"deck")
        ticker=Timer.scheduledTimer(withTimeInterval:30,repeats:true){[weak self] _ in
            Task { @MainActor in self?.activate() }
        }
        home.navigationDelegate = self
        home.uiDelegate = self
        home.isOpaque = false
        let ui = resources.appendingPathComponent("ui")
        home.loadFileURL(ui.appendingPathComponent("index.html"), allowingReadAccessTo: ui)
    }
    private func open(_ command: URL) {
        guard portal == nil,running == nil,command.scheme == "paperdeck", command.host == "connect" else { return }
        var link: String
        switch command.path {
        case "/openreview": link = "https://openreview.net/"
        case "/ieee": link = "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all"
        default:
            guard command.path.hasPrefix("/elsevier/"), let id = UUID(uuidString: command.lastPathComponent) else {return}
            link = "https://track.authorhub.elsevier.com/?uuid=" + id.uuidString.lowercased()
        }
        autoReadStarted = false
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
        waiting = nil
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
            if url.isFileURL && url.standardizedFileURL==allowedHome { decisionHandler(.allow);return }
            decisionHandler(.cancel)
            if frame.isMainFrame {
                if url.scheme == "paperdeck", url.host == "connect",
                   let page = ["/questions":"#questions","/feedback":"feedback/","/updates":"#platforms"][url.path],
                   let address = URL(string:"https://paperdeck.pilab.work/"+page) {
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
            waiting = nil
            domain.text = host
            job = nil
            read.title = "读取投稿"
            read.isEnabled = false
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === home {ready=true;activate();return}
        guard webView === portal, webView.url?.host == entry?.host else { return }
        read.isEnabled = true
        guard !autoReadStarted, job == nil,
              let script = try? String(contentsOf: resources.appendingPathComponent("ready.js"), encoding: .utf8) else {return}
        let token = UUID()
        waiting = token
        awaitList(token, script.replacingOccurrences(of: "__RUN_ID__", with: token.uuidString), 180)
    }
    private func awaitList(_ token: UUID, _ script: String, _ left: Int) {
        guard token == waiting, let site = portal, site.url?.host == entry?.host,
              job == nil, left > 0 else {return}
        site.evaluateJavaScript(script) { [weak self] value, error in
            guard let self, self.waiting == token, self.portal === site,
                  site.url?.host == self.entry?.host, error == nil else {return}
            switch value as? String {
            case "ready":
                self.refresh()
            case "limit":
                self.waiting = nil
                self.autoReadStarted = true
                self.fail("官网访问受限，请稍后再试。已保留本机记录。")
            case "wait":
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.awaitList(token, script, left - 1)
                }
            default:
                self.waiting = nil
            }
        }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "PaperDeck", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title:"取消", style:.cancel) {_ in completionHandler(false)})
        alert.addAction(UIAlertAction(title:"确认", style:.default) {_ in completionHandler(true)})
        present(alert,animated:true)
    }
    @objc private func refresh() {
        guard let site = portal, let entry, site.url?.host == entry.host, job == nil,
              let js = try? String(contentsOf: resources.appendingPathComponent("reader.js"), encoding: .utf8) else {return}
        waiting = nil
        autoReadStarted = true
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
            guard let result = try? JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any],
                  let rows = result["rows"] as? [[String:Any]],
                  let host = site.url?.host, host == self.entry?.host,
                  let provider = ["openreview.net":"OpenReview", "ieee.submission.researchexchange.com":"IEEE",
                                  "track.authorhub.elsevier.com":"Elsevier"][host],
                  rows.allSatisfy({ ($0["source"] as? String) == provider }) else {
                self.fail("无法识别投稿列表，已保留本机记录。")
                return
            }
            Task { @MainActor in
                guard token==self.job else {return}
                if await self.deliver(provider,payload,Date().timeIntervalSince1970*1000,"官网读取"){
                    self.defaults.removeObject(forKey:"paused."+provider)
                    self.defaults.set(true,forKey:"connected."+provider)
                    if token==self.job { self.dismissSite() }
                } else if token==self.job {
                    self.fail("导入未完成，请检查本机存储空间。")
                }
            }
        }
    }
}
