import UIKit
import SwiftUI
import WidgetKit
import WebKit
#if targetEnvironment(simulator)
import OSLog
// Simulator diagnostics never include web content, account identifiers, URLs or secrets.
private let syncTest = Logger(subsystem:"app.paperdeck.mobile",category:"RefreshTest")
#endif

#if !PAPERDECK_TEST_FIXTURE
@main
#endif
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

// Foreground refreshes are sequential. Finishing one platform must not
// postpone another that never got a chance to start.
struct RefreshSchedule {
    let defaults:UserDefaults
    var minutes:Int {
        defaults.object(forKey:"period")==nil ? 30:defaults.integer(forKey:"period")
    }
    func due(at now:Date=Date())->Set<String> {
        let interval=TimeInterval(minutes)*60
        guard interval>0 else {return []}
        return Set((Digest.sources+(defaults.stringArray(forKey:"additionalProfiles") ?? [])).filter { name in
            guard defaults.object(forKey:"auto."+name) as? Bool != false,
                  !defaults.bool(forKey:"denied."+name),
                  (defaults.object(forKey:"retry."+String(name.prefix{$0 != "~"})) as? Date ?? .distantPast)<=now else {return false}
            if let started=defaults.object(forKey:"refresh.started."+name) as? Date {
                // An interrupted submit leaves the pause flag in place. PortalRun
                // may read an existing session, but must not resubmit the form.
                return now.timeIntervalSince(started)>=60 || started>now
            }
            guard !defaults.bool(forKey:"paused."+name) else {return false}
            let finished=defaults.object(forKey:"refresh.finished."+name) as? Date ?? .distantPast
            return now.timeIntervalSince(finished)>=interval || finished>now
        })
    }
    func start(_ name:String,at time:Date=Date()){
        defaults.set(time,forKey:"refresh.started."+name)
    }
    func finish(_ name:String,at time:Date=Date()){
        defaults.set(time,forKey:"refresh.finished."+name)
        defaults.removeObject(forKey:"refresh.started."+name)
    }
    func reset(_ name:String){
        defaults.removeObject(forKey:"refresh.started."+name)
        defaults.removeObject(forKey:"refresh.finished."+name)
    }
    func migrate(_ snapshot:Digest){
        // The old global launch time did not mean any source had finished.
        guard defaults.object(forKey:"lastRun") != nil else {return}
        for name in Digest.sources {
            if let ms=snapshot.updated[name],defaults.object(forKey:"refresh.finished."+name)==nil {
                finish(name,at:Date(timeIntervalSince1970:ms/1000))
            }
        }
        defaults.removeObject(forKey:"lastRun")
    }
}

final class DeckController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIAdaptivePresentationControllerDelegate {
    private let store=Credentials()
    private var background:WKWebView?
    private var visibleRun:PortalRun?
    // Keep the original verification page in memory only. An automatic check
    // can continue to the next source without losing a one-time challenge.
    private struct Challenge {
        let run:PortalRun
        let web:WKWebView
        let expires:Date
    }
    private var challenges=[String:Challenge]()
    private func retainChallenge(_ run:PortalRun,_ web:WKWebView){
        let source=run.profileKey
        challenges[source]=Challenge(run:run,web:web,expires:Date().addingTimeInterval(300))
        DispatchQueue.main.asyncAfter(deadline:.now()+300){ [weak self,weak run] in
            guard let self,let run,self.challenges[source]?.run===run else {return}
            self.challenges.removeValue(forKey:source)
        }
    }
    private func takeChallenge(_ source:String)->Challenge? {
        guard let saved=challenges.removeValue(forKey:source),saved.expires>Date(),
              defaults.bool(forKey:"paused."+source) else {return nil}
        return saved
    }
    override func didReceiveMemoryWarning(){
        super.didReceiveMemoryWarning()
        challenges.removeAll()
    }
    #if targetEnvironment(simulator)
    private var requestIEEERetry=CommandLine.arguments.contains("--test-ieee-retry-once")
    // Test a real sign-in without deleting or reusing the saved website session.
    private var isolatedIEEE:WKWebsiteDataStore?=CommandLine.arguments.contains("--test-ieee-fresh") ? .nonPersistent() : nil
    private var requestTestUnlock=CommandLine.arguments.contains("--test-unlock")
    #endif
    private var preparing=false
    private var running:Task<Void,Never>?
    private var ready=false, importing=false
    private var restoreWhenActive=false
    private var lastRecovery:Date?
    private var homeNavigation:WKNavigation?
    private let retryDashboard=UIButton(type:.system)
    private var request:WidgetRoute?
    private var ticker:Timer?
    private let schedule=RefreshSchedule(defaults:.standard)
    private var availableSources:Set<String>?
    #if PAPERDECK_TEST_FIXTURE
    var makeTestWeb:((Portal,WKWebViewConfiguration)->WKWebView)?
    #endif
    private let defaults=UserDefaults.standard
    private var allowedHome:URL {resources.appendingPathComponent("ui/index.html").standardizedFileURL}
    func route(_ url:URL?){
        guard let url, let action=WidgetRoute(url:url) else {return}
        // A second widget tap during a refresh joins the run already in flight.
        if action == .refresh && (running != nil || preparing) {return}
        request=action
        if ready {activate()}
    }
    func activate(){
        guard view.window?.windowScene?.activationState == .foregroundActive else {return}
        if restoreWhenActive {loadDashboard();return}
        guard ready,portal==nil,presentedViewController==nil,!importing else {return}
        // A filter is local. It can open even while a foreground refresh is running.
        if let action=request, action != .refresh, action != .settings {
            request=nil
            home.callAsyncJavaScript("return window.showWidgetList(action)",
                arguments:["action":action.rawValue],in:nil,in:.page,completionHandler:nil)
        }
        guard running==nil else {return}
        importing=true
        Task {
            await clearSwitchedSessions()
            await consume()
            importing=false
            guard ready,view.window?.windowScene?.activationState == .foregroundActive else {return}
            if request == .settings {request=nil;_ = try? await home.evaluateJavaScript("window.showSettings()");return}
            if request == .refresh {request=nil;start(true);return}
            if request != nil {activate();return}
            #if targetEnvironment(simulator)
            if requestTestUnlock {
                requestTestUnlock=false
                if store.locked {accounts(true,only:CommandLine.arguments.contains("--test-ieee-only") ? .ieee : nil)}
                return
            }
            #endif
            due()
        }
    }
    private func due(){
        if defaults.object(forKey:"lastRun") != nil {schedule.migrate(Shared.snapshot)}
        let sources=schedule.due()
        guard !sources.isEmpty,availableSources?.isDisjoint(with:sources) != true else {return}
        start(false,scheduled:sources)
    }
    private func accounts(_ resume:Bool=false,only:Portal?=nil){
        guard presentedViewController==nil, !preparing,running==nil,portal==nil,!store.busy else {return}
        availableSources=nil
        challenges.removeAll()
        store.lock()
        let sheet=UIHostingController(rootView:AccountSheet(store:store,resume:resume,textScale:Shared.snapshot.textScale){[weak self] sync in
            guard let self else {return}
            self.dismiss(animated:true){
                Task { @MainActor in
                    await self.clearSwitchedSessions()
                    self.store.lock()
                    #if targetEnvironment(simulator)
                    if resume && CommandLine.arguments.contains("--enroll-device-login") {
                        let stored=await self.store.refreshAccounts()
                        let ok=stored.ieee != nil && self.store.locked
                        syncTest.notice("deviceLogin enrolled=\(ok,privacy:.public)")
                        return
                    }
                    #endif
                    if sync {
                        if self.request == .refresh && only == nil {self.request=nil}
                        self.start(true,only:only)
                    }
                    else {
                        self.publishProfiles()
                        _ = try? await self.home.evaluateJavaScript("notice('账号设置已关闭')")
                    }
                    if self.request != nil {self.activate()}
                }
            }
        })
        sheet.overrideUserInterfaceStyle = .dark
        sheet.presentationController?.delegate=self
        present(sheet,animated:true)
    }
    func presentationControllerDidDismiss(_ presentationController:UIPresentationController){
        // Interactive dismissal does not invoke AccountSheet's close callback.
        if request != nil {activate()}
    }
    private func clearSwitchedSessions() async {
        for name in Portal.managed where defaults.bool(forKey:"reset."+name.rawValue) {
            await resetSession(name)
            defaults.removeObject(forKey:"reset."+name.rawValue)
        }
    }
    private func resetSession(_ site:Portal) async {
        challenges.removeValue(forKey:site.rawValue)
        let types=WKWebsiteDataStore.allWebsiteDataTypes()
        if site.usesAuthorDashboard {
            await WKWebsiteDataStore(forIdentifier:site.storeID).removeData(ofTypes:types,modifiedSince:.distantPast)
            return
        }
        let db=WKWebsiteDataStore.default()
        let hosts=site == .openReview ? ["openreview.net"]:site == .springer ? ["springernature.com"]:["ieee.org","researchexchange.com","scienceconnect.io"]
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
        case "openProfile":
            guard let key=command["profile"] as? String,
                  (defaults.stringArray(forKey:"additionalProfiles") ?? []).contains(key),
                  let p=Portal(rawValue:String(key.prefix{$0 != "~"})) else {return}
            start(true,only:p,profile:key)
        case "refresh":start(true)
        case "summary":
            guard let data=try? JSONSerialization.data(withJSONObject:command["value"] ?? [:]),
                  let digest=try? JSONDecoder().decode(Digest.self,from:data),digest != Shared.snapshot else {return}
            let caption=UIFont.preferredFont(forTextStyle:.caption1)
            domain.font=caption.withSize(caption.pointSize*digest.textScale)
            do {try Shared.publish(digest);WidgetCenter.shared.reloadTimelines(ofKind:Digest.kind)}
            catch {home.evaluateJavaScript("notice('未能更新小组件，请检查 App Group 配置')")}
        default:break
        }
    }
    private func deliver(_ source:String,_ payload:String,_ time:Double,_ origin:String,profile:String?=nil) async->Bool {
        guard (try? Shared.validate(Data(payload.utf8),source:source)) != nil else {return false}
        let saved=try? await home.callAsyncJavaScript("return window.mergeDelivery(source,payload,time,origin,profile)",
            arguments:["source":source,"payload":payload,"time":time,"origin":origin,"profile":profile ?? source],in:nil,contentWorld:.page)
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
        if presentedViewController is UIHostingController<AccountSheet> {
            store.lock()
            dismiss(animated:false)
        }
        // Leave a foreground verification intact while the user checks their email.
        if visibleRun != nil {return}
        running?.cancel()
        background?.stopLoading()
    }
    private func start(_ manual:Bool,only:Portal?=nil,scheduled:Set<String> = [],profile:String?=nil){
        guard ready,!preparing,running==nil,portal==nil,presentedViewController==nil,!store.busy,
              view.window?.windowScene?.activationState == .foregroundActive else {return}
        preparing=true
        if manual {home.evaluateJavaScript("window.busySync(true)")}
        Task { @MainActor in
            // Also release the controls if the device locks or no source is connected.
            defer {if running==nil {home.evaluateJavaScript("window.busySync(false)",completionHandler:nil)}}
            await clearSwitchedSessions()
            let saved=await store.refreshAccounts(manual:manual)
            preparing=false
            guard ready,view.window?.windowScene?.activationState == .foregroundActive,
                  UIApplication.shared.isProtectedDataAvailable,
                  running==nil,portal==nil,presentedViewController==nil else {return}
            begin(manual,only:only,saved:saved,scheduled:scheduled,profile:profile)
        }
    }
    // Rebuild the selector on cold start and Save Only, without accessing credentials.
    @discardableResult private func publishProfiles()->[(Portal,String,UUID)] {
        var profiles=[(Portal,String,UUID)]()
        let keys=defaults.stringArray(forKey:"additionalProfiles") ?? []
        let aliases=defaults.dictionary(forKey:"profileAliases") as? [String:String] ?? [:]
        var groups=[String:[[String:String]]]()
        for p in Portal.managed {
            groups[p.rawValue]=[["key":p.rawValue,"label":aliases[p.key] ?? "主账号"]]
        }
        for key in keys {
            guard let p=Portal(rawValue:String(key.prefix{$0 != "~"})),
                  let id=AccountVault.Profile.identifier(key) else {continue}
            profiles.append((p,key,id))
            let alias=defaults.string(forKey:"alias."+key) ?? ""
            let n=(groups[p.rawValue]?.count ?? 0)+1
            groups[p.rawValue]?.append(["key":key,"label":alias.isEmpty ? "账号 "+String(n):alias])
        }
        home.callAsyncJavaScript("window.profileChoices(groups)",arguments:["groups":groups],in:nil,in:.page,completionHandler:nil)
        return profiles
    }
    private func begin(_ manual:Bool,only:Portal?,saved:AccountVault.Accounts,scheduled:Set<String>,profile:String?){
        var targets:[(Portal,AccountSecret?,String,UUID?)]=[(.openReview,saved.review,"OpenReview",nil),(.ieee,saved.ieee,"IEEE",nil),(.springer,saved.springer,"Springer Nature",nil),(.taylor,saved.taylor,"Taylor & Francis",nil),(.wiley,saved.wiley,"Wiley",nil)]
        for (p,key,id) in publishProfiles() {
            let secret=saved.extras?.first{$0.profile.key==key && $0.profile.portal==p}?.secret
            targets.append((p,secret,key,id))
        }
        let connected=targets.filter { _,secret,key,_ in
            secret != nil || defaults.bool(forKey:"connected."+key)
        }
        let links=saved.trackers ?? []
        if only==nil {
            availableSources=Set(connected.map{$0.2})
            if !links.isEmpty {availableSources?.insert("Elsevier")}
        }
        let selected=only != nil ? targets.filter{$0.0==only && $0.2==(profile ?? only?.rawValue)}:connected.filter{manual || scheduled.contains($0.2)}
        let trackers=only==nil && (manual || scheduled.contains("Elsevier")) ? links:[]
        guard !selected.isEmpty || !trackers.isEmpty else {
            if manual && !store.locked {accounts()}
            else if manual {home.evaluateJavaScript("notice('请在账号设置中启用本机自动登录')")}
            return
        }
        if !manual {home.evaluateJavaScript("window.busySync(true)")}
        running=Task { [self] in
            defer {
                background?.removeFromSuperview();background=nil;running=nil
                home.evaluateJavaScript("window.busySync(false)",completionHandler:nil)
                if request != nil {activate()}
            }
            for (source,secret,name,identifier) in selected {
                guard !Task.isCancelled else {return}
                let allow=defaults.object(forKey:"auto."+name) as? Bool ?? true
                schedule.start(name)
                let savedPage=manual ? takeChallenge(name):nil
                let web:WKWebView
                if let savedPage {web=savedPage.web}
                else {
                    let configuration=WKWebViewConfiguration()
                    if let identifier=identifier ?? (source.usesAuthorDashboard ? source.storeID:nil) {configuration.websiteDataStore=WKWebsiteDataStore(forIdentifier:identifier)}
                    #if targetEnvironment(simulator)
                    if source == .ieee,identifier==nil,let isolatedIEEE {configuration.websiteDataStore=isolatedIEEE}
                    #endif
                    #if PAPERDECK_TEST_FIXTURE
                    guard let makeTestWeb else {preconditionFailure("A portal test must use synthetic HTML")}
                    web=makeTestWeb(source,configuration)
                    #else
                    web=WKWebView(frame:view.bounds,configuration:configuration)
                    #endif
                }
                backdrop.placeBehind(web)
                background=web
                let run=savedPage?.run ?? PortalRun(source,assets:resources,profile:name)
                defer {
                    if visibleRun===run {hideLogin()}
                    web.removeFromSuperview();background=nil
                }
                // A scheduled foreground login can also be rejected. Keep its
                // response available, without opening a page on routine timers.
                let showSite:(String,String)->Void={ [weak self,weak run,weak web] message,host in
                    guard let self, let run,let web,self.background===web else {return}
                    self.showLogin(web,run:run,message:message,host:host)
                }
                if manual {run.presentPage=showSite}
                else {run.presentLoginFailure=showSite}
                #if targetEnvironment(simulator)
                if requestIEEERetry && manual && only == .ieee && allow && secret != nil {
                    requestIEEERetry=false
                    run.retryAfterUnlock=true
                }
                let available=secret != nil && self.store.locked
                syncTest.notice("\(name, privacy:.public) start manual=\(manual, privacy:.public) credentialsWhileEditorLocked=\(available,privacy:.public)")
                #endif
                do {
                    let raw=try await run.run(in:web,account:allow && savedPage==nil ? secret:nil,interactive:manual,visible:only != nil)
                    try Task.checkCancellation()
                    guard await deliver(source.rawValue,raw,Date().timeIntervalSince1970*1000,run.attempted ? "自动登录":"已刷新",profile:name)
                    else {throw SubmissionReadError("保存失败，已保留原记录")}
                    schedule.finish(name)
                    defaults.set(true,forKey:"connected."+name)
                    #if targetEnvironment(simulator)
                    let count = ((try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? [String:Any])?["rows"] as? [Any]
                    syncTest.notice("\(name, privacy:.public) saved loginAttempt=\(run.attempted, privacy:.public) rows=\(count?.count ?? -1, privacy:.public)")
                    #endif
                    if source == .ieee {
                        if visibleRun===run {
                            web.removeFromSuperview()
                            hideLogin()
                            backdrop.placeBehind(web)
                        }
                        let overview=IEEEOverviewReader()
                        let updated=await overview.read(web:web,home:home,payload:raw,assets:resources)
                        if overview.limited {
                            defaults.set(Date().addingTimeInterval(300),forKey:"retry.IEEE")
                            _ = try? await home.evaluateJavaScript("window.updateSource('IEEE','列表已更新，作者详情限流',false,0)")
                        }
                        #if targetEnvironment(simulator)
                        syncTest.notice("IEEE bylines saved=\(updated,privacy:.public)")
                        #endif
                    }
                }catch {
                    if Task.isCancelled {return}
                    if run.pendingVerification {retainChallenge(run,web)}
                    schedule.finish(name)
                    let msg=(error as? SubmissionReadError)?.message ?? "读取失败，请稍后重试"
                    #if targetEnvironment(simulator)
                    let reason = ["限流","验证","账号","密码","超时","网络","读取","保存","登录"].first(where:{msg.contains($0)}) ?? "other"
                    syncTest.notice("\(name, privacy:.public) failed loginAttempt=\(run.attempted, privacy:.public) reason=\(reason, privacy:.public)")
                    #endif
                    _ = try? await home.callAsyncJavaScript("window.updateSource(name,msg,false,0)",
                        arguments:["name":name,"msg":msg],in:nil,contentWorld:.page)
                }
            }
            if !trackers.isEmpty && !Task.isCancelled {
                schedule.start("Elsevier")
                await updateTrackers(trackers)
                if !Task.isCancelled {schedule.finish("Elsevier")}
            }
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
            backdrop.placeBehind(web)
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
    private let backdrop = PortalBackdrop()
    private let stack = UIStackView()
    private let toolbar = UIToolbar()
    private let domain = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        #if targetEnvironment(simulator)
        // Used only for the explicitly opted-in test simulator.
        if CommandLine.arguments.contains("--enroll-device-login") {defaults.set(true,forKey:DeviceLogin.option)}
        if CommandLine.arguments.contains("--accept-cookie-banners") {defaults.set(true,forKey:CookieChoice.key)}
        #endif
        backdrop.install(in:view)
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
        let caption=UIFont.preferredFont(forTextStyle:.caption1)
        domain.font=caption.withSize(caption.pointSize*Shared.snapshot.textScale)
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
        home.backgroundColor=backdrop.backgroundColor
        home.scrollView.backgroundColor=backdrop.backgroundColor
        home.underPageBackgroundColor=backdrop.backgroundColor
        retryDashboard.setTitle("投稿列表加载失败，点此重试",for:.normal)
        retryDashboard.accessibilityIdentifier="dashboard-retry"
        retryDashboard.addTarget(self,action:#selector(loadDashboard),for:.touchUpInside)
        retryDashboard.translatesAutoresizingMaskIntoConstraints=false
        retryDashboard.backgroundColor=backdrop.backgroundColor
        home.addSubview(retryDashboard)
        NSLayoutConstraint.activate([
            retryDashboard.leadingAnchor.constraint(equalTo:home.leadingAnchor),
            retryDashboard.trailingAnchor.constraint(equalTo:home.trailingAnchor),
            retryDashboard.centerYAnchor.constraint(equalTo:home.centerYAnchor),
            retryDashboard.heightAnchor.constraint(greaterThanOrEqualToConstant:52)])
        loadDashboard()
    }
    @objc private func loadDashboard(){
        ready=false
        restoreWhenActive=false
        retryDashboard.isHidden=true
        homeNavigation=home.loadFileURL(allowedHome,allowingReadAccessTo:allowedHome.deletingLastPathComponent())
        if homeNavigation==nil {dashboardFailed()}
    }
    private func dashboardFailed(){
        ready=false
        restoreWhenActive=false
        retryDashboard.isHidden=false
        home.bringSubviewToFront(retryDashboard)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){
        guard webView === home else {portalFailed(webView,"追踪页面已关闭");return}
        // Reload the bundled UI, never resubmit a login or interrupt a visible challenge.
        ready=false
        homeNavigation=nil
        if let lastRecovery,Date().timeIntervalSince(lastRecovery)<15 {dashboardFailed();return}
        lastRecovery=Date()
        restoreWhenActive=true
        activate()
    }
    private func navigationFailed(_ webView:WKWebView,_ navigation:WKNavigation?,_ error:Error){
        if (error as? URLError)?.code == .cancelled {return}
        if webView === home {
            if navigation === homeNavigation {dashboardFailed()}
        }else{
            portalFailed(webView,"追踪页加载失败，请检查网络")
        }
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        navigationFailed(webView,navigation,error)
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        navigationFailed(webView,navigation,error)
    }
    private func portalFailed(_ web:WKWebView,_ message:String){
        guard web === portal else {return}
        job=nil
        waiting=nil
        read.title="读取投稿"
        read.isEnabled=false
        let china=entry?.host==ElsevierLinks.china
        back.title=china ? "按稿号查询" : "重新加载"
        domain.text=message
    }
    // Keep the same WKWebView and navigation delegate so that the portal retains
    // its challenge, form state and cookies across the handoff.
    private func showLogin(_ web:WKWebView,run:PortalRun,message:String,host:String) {
        if visibleRun==nil {
            visibleRun=run
            home.isHidden=true
            web.removeFromSuperview()
            web.isUserInteractionEnabled=true
            web.accessibilityElementsHidden=false
            stack.addArrangedSubview(web)
            toolbar.items=[UIBarButtonItem(title:"关闭",style:.plain,target:self,action:#selector(dismissSite)),
                           .flexibleSpace(),UIBarButtonItem(title:run.source.rawValue,style:.plain,target:nil,action:nil)]
            toolbar.isHidden=false
            domain.isHidden=false
            domain.numberOfLines=2
        }
        domain.text=host+"\n"+message
    }
    private func hideLogin(){
        visibleRun=nil
        toolbar.items=[UIBarButtonItem(title:"关闭",style:.plain,target:self,action:#selector(dismissSite)),.flexibleSpace(),back,.flexibleSpace(),read]
        toolbar.isHidden=true
        domain.isHidden=true
        domain.numberOfLines=1
        home.isHidden=false
    }
    private func open(_ command: URL) {
        guard portal == nil,running == nil,command.scheme == "paperdeck", command.host == "connect" else { return }
        switch command.path {
        case "/openreview": start(true,only:.openReview);return
        case "/taylor": start(true,only:.taylor);return
        case "/wiley": start(true,only:.wiley);return
        case "/springer": start(true,only:.springer);return
        case "/ieee": start(true,only:.ieee);return
        default:
            guard command.query==nil,command.fragment==nil else {return}
            if command.path=="/elsevier-cn" {openOfficial(ElsevierLinks.query,in:WKWebView());return}
            let key=command.lastPathComponent
            if command.path=="/elsevier-cn/"+key,let url=ElsevierLinks.chinaURL(key) {openOfficial(url,in:WKWebView());return}
            if command.path=="/elsevier-em/"+key,let url=ElsevierLinks.journalURL(key) {openOfficial(url,in:WKWebView());return}
            guard command.path=="/elsevier/"+key,let id=UUID(uuidString:key) else {return}
            openTracker(id,in:WKWebView())
        }
    }
    func openTracker(_ id:UUID,in site:WKWebView) {
        openOfficial(ElsevierLinks.hubURL(id),in:site)
    }
    private func openOfficial(_ url:URL,in site:WKWebView) {
        guard portal==nil,running==nil,!preparing else {return}
        entry=url
        home.isHidden = true
        CookieChoice.configure(site,assets:resources)
        site.navigationDelegate = self
        site.allowsBackForwardNavigationGestures = true
        toolbar.isHidden = false
        domain.isHidden = false
        stack.addArrangedSubview(site)
        portal = site
        reloadList()
    }
    @objc private func reloadList() {
        guard let entry,let portal else {return}
        waiting=nil
        job=nil
        autoReadStarted=false
        domain.text=entry.host
        let china=entry.host==ElsevierLinks.china
        back.title=china ? "按稿号查询" : "重新加载"
        read.title="读取投稿"
        read.isEnabled=false
        portal.load(URLRequest(url:china && portal.url != nil ? ElsevierLinks.query : entry,timeoutInterval:25))
    }
    @objc private func dismissSite() {
        if let run=visibleRun {
            run.dismiss()
            background?.stopLoading()
            return
        }
        waiting = nil
        job = nil
        portal?.stopLoading()
        portal?.removeFromSuperview()
        portal = nil
        entry = nil
        toolbar.isHidden = true
        domain.isHidden = true
        home.isHidden = false
        if request != nil {activate()}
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
        let managerSSO=entry?.host==ElsevierLinks.manager && ["id.elsevier.com","auth.elsevier.com"].contains(host)
        if frame.isMainFrame && entry?.host==ElsevierLinks.china && !url.path.hasPrefix("/st-wechat/") {decisionHandler(.cancel);return}
        guard !frame.isMainFrame || host == entry?.host || sso || managerSSO else {decisionHandler(.cancel);return}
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
        if webView === home {
            guard navigation === homeNavigation else {return}
            home.evaluateJavaScript("typeof window.mergeDelivery==='function' && typeof window.showWidgetList==='function' && typeof window.busySync==='function'"){ [weak self] value,_ in
                guard let self,navigation === self.homeNavigation else {return}
                guard value as? Bool==true else {self.dashboardFailed();return}
                self.ready=true
                self.publishProfiles()
                if self.preparing || self.running != nil {self.home.evaluateJavaScript("window.busySync(true)",completionHandler:nil)}
                self.activate()
            }
            return
        }
        guard webView === portal, webView.url?.host == entry?.host else { return }
        read.isEnabled = true
        if [ElsevierLinks.china,ElsevierLinks.manager].contains(entry?.host ?? "") {return}
        guard !autoReadStarted, job == nil,
              let script = try? String(contentsOf: resources.appendingPathComponent("ready.js"), encoding: .utf8) else {return}
        let token = UUID()
        waiting = token
        awaitList(token, script.replacingOccurrences(of: "__RUN_ID__", with: token.uuidString), 180)
    }
    private func awaitList(_ token: UUID, _ script: String, _ left: Int) {
        guard token == waiting, let site = portal, site.url?.host == entry?.host,
              job == nil else {return}
        guard left>0 else {portalFailed(site,"等待追踪页超时");return}
        site.evaluateJavaScript(script) { [weak self] value, error in
            guard let self, self.waiting == token, self.portal === site,
                  site.url?.host == self.entry?.host else {return}
            guard error==nil else {self.portalFailed(site,"无法读取追踪页");return}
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
                                  ElsevierLinks.hub:"Elsevier",ElsevierLinks.china:"Elsevier",ElsevierLinks.manager:"Elsevier"][host],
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
