// Compile only for the isolated simulator test application. No live sign-ins.
#if targetEnvironment(simulator)
import UIKit
import SwiftUI
import WebKit

@main
final class TestDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = TestScene.self
        return config
    }
}
final class TestScene: UIResponder, UIWindowSceneDelegate {
    var window:UIWindow?
    var started=false
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene=scene as? UIWindowScene else {return}
        let window=UIWindow(windowScene:scene)
        window.rootViewController=UIViewController()
        window.makeKeyAndVisible()
        self.window=window
    }
    private func verifyRefreshSchedule(){
        let suite="paperdeck.test.clock."+UUID().uuidString
        let d=UserDefaults(suiteName:suite)!
        defer {d.removePersistentDomain(forName:suite)}
        let clock=RefreshSchedule(defaults:d),now=Date(timeIntervalSince1970:1_800_000_000)
        precondition(clock.minutes==30)
        for disabled in ["0" as Any,0] {
            d.set(disabled,forKey:"period")
            precondition(clock.due(at:now).isEmpty)
        }
        d.set(30,forKey:"period")
        d.set(now,forKey:"lastRun")
        clock.migrate(Digest(updated:["OpenReview":now.timeIntervalSince1970*1000,"IEEE":now.addingTimeInterval(-3600).timeIntervalSince1970*1000]))
        precondition(clock.due(at:now)==["IEEE","Springer Nature","Taylor & Francis","Wiley","Frontiers","BMJ"])
        d.set(false,forKey:"auto.Taylor & Francis")
        d.set(false,forKey:"auto.Wiley")
        d.set(false,forKey:"auto.Frontiers")
        d.set(false,forKey:"auto.BMJ")
        d.set(false,forKey:"auto.Springer Nature")
        let alt="IEEE~00000000000000000000000000000007"
        d.set([alt],forKey:"additionalProfiles")
        precondition(clock.due(at:now).contains(alt))
        d.set(true,forKey:"denied."+alt)
        precondition(!clock.due(at:now).contains(alt) && clock.due(at:now).contains("IEEE"))
        d.set(true,forKey:"auto.Elsevier")
        precondition(!clock.due(at:now).contains("Elsevier"))
        clock.start("IEEE",at:now)
        let restart=RefreshSchedule(defaults:d)
        precondition(restart.due(at:now.addingTimeInterval(59)).isEmpty)
        precondition(restart.due(at:now.addingTimeInterval(60))==["IEEE"])
        d.set(now.addingTimeInterval(300),forKey:"retry.IEEE")
        precondition(restart.due(at:now.addingTimeInterval(299)).isEmpty)
        precondition(restart.due(at:now.addingTimeInterval(300))==["IEEE"])
        restart.finish("IEEE",at:now.addingTimeInterval(300))
        precondition(restart.due(at:now.addingTimeInterval(1800))==["OpenReview"])
        d.set(true,forKey:"denied.OpenReview")
        d.set(true,forKey:"paused.IEEE")
        precondition(restart.due(at:now.addingTimeInterval(2100)).isEmpty)
        print("PASS independent clocks, migration, manual-only period, cooldown, limits and login blocks")
    }
    func sceneDidBecomeActive(_ scene:UIScene){
        guard !started,let controller=window?.rootViewController else {return}
        started=true
        setbuf(stdout,nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+190){print("Suite timeout");exit(2)}
        Task { @MainActor in
            do {
                if let phase=CommandLine.arguments.first(where:{$0.hasPrefix("--account-")}){
                    try await AccountFlow.run(phase)
                    exit(0)
                }
                verifyRefreshSchedule()
                // A bright portal must stay behind an opaque cover even in the
                // bottom inset, after rotation and after returning from login.
                let host=UIView(frame:controller.view.bounds)
                controller.view.addSubview(host)
                let cover=PortalBackdrop()
                cover.install(in:host)
                let site=WKWebView(frame:host.bounds)
                site.backgroundColor = .white
                for size in [CGSize(width:390,height:844),CGSize(width:844,height:390)] {
                    host.addSubview(site)
                    cover.placeBehind(site)
                    host.frame.size=size
                    host.layoutIfNeeded()
                    precondition(cover.frame==host.bounds && cover.isOpaque && host.subviews.last===cover)
                    precondition(site.window != nil && !site.isUserInteractionEnabled && site.accessibilityElementsHidden)
                    let image=UIGraphicsImageRenderer(size:size).image{ctx in host.layer.render(in:ctx.cgContext)}
                    var pixel=[UInt8](repeating:0,count:4)
                    let ctx=CGContext(data:&pixel,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                    ctx.draw(image.cgImage!,in:CGRect(x:0,y:0,width:size.width,height:size.height))
                    precondition(pixel[3]==255 && pixel.prefix(3).allSatisfy{$0<20})
                }
                host.removeFromSuperview()
                print("PASS opaque portal cover and bottom inset in portrait and landscape")
                try WidgetLayout.verify()
                let assets=Bundle.main.bundleURL.appendingPathComponent("DeckAssets")
                try await Flow.run(bounds:controller.view.bounds,assets:assets,temp:FileManager.default.temporaryDirectory){controller.view=$0}
                controller.view=UIView(frame:controller.view.bounds)
                try await WidgetLinks.run(assets:assets){controller.view.addSubview($0)}
                try await verifyAccountNavigation()
                print("PASS iOS WebKit suite")
                exit(0)
            } catch {print("FAIL iOS WebKit suite",error);exit(1)}
        }
    }

    // Exercise the native sheet and the actual script bridge with a blank, isolated account store.
    @MainActor private func verifyAccountNavigation() async throws {
        precondition(Bundle.main.bundleIdentifier=="app.paperdeck.test.fixture")
        let defaults=UserDefaults.standard
        defaults.set(0,forKey:"period")
        defaults.set(false,forKey:DeviceLogin.option)
        for site in [Portal.ieee,Portal.openReview] {
            defaults.set(false,forKey:"connected."+site.rawValue)
        }
        // These marker cookies exist only inside the disposable fixture. No site
        // is contacted. Switching one account must leave the other site alone.
        let jar=WKWebsiteDataStore.default().httpCookieStore
        let hosts=["openreview.net","api2.openreview.net","services10.ieee.org","ieee.submission.researchexchange.com","www.scienceconnect.io","unrelated.invalid"]
        for host in hosts {
            let cookie=HTTPCookie(properties:[.name:"pd_fixture",.value:"test",.path:"/",.domain:host,.secure:"TRUE"])!
            await jar.setCookie(cookie)
        }
        func markers() async ->Set<String>{
            let cookies=await jar.allCookies()
            return Set(cookies.filter{$0.name=="pd_fixture"}.map{$0.domain.trimmingCharacters(in:CharacterSet(charactersIn:"."))})
        }
        guard await markers()==Set(hosts) else {throw SubmissionReadError("Test marker setup failed")}
        defaults.set(true,forKey:"reset.IEEE")
        defaults.removeObject(forKey:"reset.OpenReview")
        let deck=DeckController()
        self.window!.rootViewController=deck
        let stack=deck.view.subviews.compactMap{$0 as? UIStackView}.first!
        let home=stack.arrangedSubviews.compactMap{$0 as? WKWebView}.first!
        func waitFor(line:Int = #line, _ done:()->Bool) async throws{
            for _ in 0..<200 {
                if done(){return}
                try await Task.sleep(nanoseconds:50_000_000)
            }
            print("FAIL native transition at",line);exit(1)
        }
        try await waitFor{home.url != nil && !home.isLoading}
        try await waitFor{!defaults.bool(forKey:"reset.IEEE")}
        guard await markers()==Set(["openreview.net","api2.openreview.net","unrelated.invalid"]) else {
            throw SubmissionReadError("IEEE reset missed a marker or affected another site")
        }
        defaults.set(true,forKey:"reset.OpenReview")
        // Initial reset can finish before the controller's import has yielded.
        try await waitFor {
            if !defaults.bool(forKey:"reset.OpenReview") { return true }
            deck.activate()
            return false
        }
        guard await markers()==Set(["unrelated.invalid"]) else {throw SubmissionReadError("OpenReview reset scope")}
        print("PASS WebKit session isolation after IEEE and OpenReview switches")
        try await Task.sleep(nanoseconds:350_000_000)
        _ = try await home.evaluateJavaScript("""
            save([Deck.clean({title:'Example',source:'IEEE',venue:'Demo',id:'a',status:'pending'})]);
            $('more').click();
            $('settings').elements.author.value='Draft';
            document.querySelector('.account-link').click()
            """)
        try await waitFor{deck.presentedViewController is UIHostingController<AccountSheet>}
        try await Task.sleep(nanoseconds:650_000_000)
        deck.route(WidgetRoute.pending.url)
        let sheet=deck.presentedViewController as! UIHostingController<AccountSheet>
        sheet.rootView.close(false)
        try await waitFor{deck.presentedViewController==nil}
        try await Task.sleep(nanoseconds:350_000_000)
        let draft=try await home.evaluateJavaScript("modal.open && $('settings').elements.author.value==='Draft' && filter===0")
        guard draft as? Bool == true else {print("FAIL native draft");exit(1)}
        print("PASS native accounts leave draft intact")
        _ = try await home.evaluateJavaScript("$('close').click()")
        try await Task.sleep(nanoseconds:300_000_000)
        let filtered=try await home.evaluateJavaScript("filter===1 && !modal.open")
        guard filtered as? Bool == true else {print("FAIL delayed widget navigation after closing native accounts");exit(1)}
        print("PASS native queued filter")
        // Trigger the same delegate event as a system eviction without terminating other WebViews.
        _ = try await home.evaluateJavaScript("""
            window.beforeEviction=true;
            localStorage.setItem('paperdeck.fontPercent','115');
            window.updateSource('IEEE','已刷新 · 1 篇',true,1700000000000);
            """)
        home.navigationDelegate?.webViewWebContentProcessDidTerminate?(home)
        deck.route(WidgetRoute.accepted.url)
        func waitForJS(_ condition:String,attempts:Int=70) async throws {
            for _ in 0..<attempts {
                if !home.isLoading,(try? await home.evaluateJavaScript(condition)) as? Bool==true {return}
                try await Task.sleep(nanoseconds:50_000_000)
            }
            print("FAIL dashboard recovery",condition);exit(1)
        }
        try await waitForJS("""
            !window.beforeEviction && records.length===1 && records[0].id==='a' && filter===2
            && document.documentElement.style.getPropertyValue('--text-scale')==='1.15'
            && document.querySelector('.sync-status time') && !$('sync-all').disabled
            """)
        print("PASS dashboard restores paper, scale, sync time, controls and queued filter after termination callback")
        // A second crash in quick succession must stop rather than loop.
        _ = try await home.evaluateJavaScript("window.retrySentinel=true;localStorage.setItem('paperdeck.sync','{invalid')")
        home.navigationDelegate?.webViewWebContentProcessDidTerminate?(home)
        let retry=home.subviews.compactMap{$0 as? UIButton}.first{$0.accessibilityIdentifier=="dashboard-retry"}!
        precondition(!retry.isHidden)
        retry.sendActions(for:.touchUpInside)
        try await waitForJS("!window.retrySentinel && records[0].id==='a' && typeof window.busySync==='function' && document.querySelector('.sync-status').innerText.includes('未刷新')")
        precondition(retry.isHidden)
        print("PASS repeated termination guard, manual retry and damaged status cache recovery")
        func queryPanel() -> UIStackView? {
            deck.view.subviews.compactMap { $0 as? UIStackView }.first {
                $0.arrangedSubviews.first is UIButton && $0.arrangedSubviews.last is WKWebView
            }
        }
        _ = try await home.evaluateJavaScript("""
            connect(2);
            for(const [key,text] of Object.entries({number:'ABC-01R1',last:'Test',first:'Sample'}))
                document.querySelector('[data-els='+key+']').value=text;
            document.querySelector('[data-els=consent]').click();
            document.querySelector('.els-actions button').click();
        """)
        try await waitFor { queryPanel()?.alpha == 1 }
        let remote = queryPanel()!.arrangedSubviews.last as! WKWebView
        let challenge = try await remote.evaluateJavaScript("document.body.innerText.includes('安全验证') && !window.webkit?.messageHandlers?.deck")
        precondition(challenge as? Bool == true)
        remote.loadHTMLString(ElsevierFixture.details("0"), baseURL: ElsevierLinks.chinaURL("offline_reference")!)
        try await waitFor { queryPanel() == nil }
        try await waitForJS("records.length===2 && records.some(p=>p.number==='ABC-01R1'&&String(p.reviewsCompleted)==='0') && !modal.open && window.elsevier.has()")
        _ = try await home.evaluateJavaScript("window.elsevier.refresh(false)")
        try await waitForJS("records.length===2 && records.some(p=>String(p.reviewsCompleted)==='1')")
        try await waitFor { queryPanel() == nil }
        _ = try await home.evaluateJavaScript("save(records.filter(p=>p.id==='a'))")
        print("PASS Elsevier local form, isolated WKWebView, challenge and silent recheck")
        let site=OfflineQuery(frame:stack.bounds)
        deck.openQueryFixture(in:site)
        let toolbar=stack.arrangedSubviews.compactMap{$0 as? UIToolbar}.first!
        let label=stack.arrangedSubviews.compactMap{$0 as? UILabel}.first!
        let retryPage=toolbar.items!.first{$0.title=="按稿号查询"}!
        precondition(home.isHidden && label.text?.contains("网络")==true && site.loads==1)
        precondition(toolbar.items!.last?.isEnabled==false)
        UIApplication.shared.sendAction(retryPage.action!,to:retryPage.target,from:retryPage,for:nil)
        precondition(site.loads==2 && label.text?.contains("已关闭")==true)
        deck.route(WidgetRoute.pending.url)
        let close=toolbar.items!.first!
        UIApplication.shared.sendAction(close.action!,to:close.target,from:close,for:nil)
        try await waitForJS("records.length===1 && filter===1")
        precondition(!home.isHidden && site.superview==nil)
        print("PASS offline manuscript query, explicit retry, terminated page, close and queued filter")
        _ = try await home.evaluateJavaScript("$('sync-all').click()")
        try await waitFor{deck.presentedViewController is UIHostingController<AccountSheet>}
        try await Task.sleep(nanoseconds:600_000_000)
        let free=try await home.evaluateJavaScript("!$('sync-all').disabled")
        guard free as? Bool == true else {print("FAIL refresh stuck");exit(1)}
        print("PASS empty account handoff and refresh release")
        deck.pause()
        try await waitFor{deck.presentedViewController==nil}
        deck.activate()
        deck.route(WidgetRoute.overview.url)
        try await waitForJS("filter===0 && records.length===1 && !$('sync-all').disabled")
        print("PASS background locks account sheet, foreground resumes saved list and routes")
        precondition(Bundle.main.object(forInfoDictionaryKey:"PaperDeckGroup") as? String=="group.app.paperdeck.test.fixture")
        guard Shared.folder != nil else {throw SubmissionReadError("Missing test App Group")}
        try await waitFor{Shared.snapshot.active==1 && Shared.snapshot.fontPercent==115}
        let sample=#"{"rows":[{"source":"OpenReview","venue":"WWW 2027","number":"110","title":"Synthetic conference","status":"Accepted","authors":["Amy Lee","Bo Yu"],"averageRating":"6.50"}]}"#
        _=try await home.evaluateJavaScript("save(records,'Amy Lee');$('add').click();$('form').elements.title.value='Keep me'")
        let count=try Shared.enqueue(sample,source:"OpenReview")
        precondition(count==1 && Shared.incoming().count==1)
        deck.activate()
        try await waitFor{Shared.incoming().isEmpty && Shared.snapshot.active==2}
        try await waitForJS("records.length===2 && modal.open && $('form').elements.title.value==='Keep me'")
        let digest=Shared.snapshot
        precondition(digest.roles.first==1 && digest.pending==1 && digest.accepted==1 && digest.health["OpenReview"]=="ok")
        _=try await home.evaluateJavaScript("$('close').click()")
        _=try Shared.enqueue(sample,source:"OpenReview")
        deck.activate()
        try await waitFor{Shared.incoming().isEmpty}
        try await waitForJS("records.length===2 && document.querySelector('.score-value')?.textContent==='6.50/10'")
        precondition(Shared.snapshot.active==2)
        do {
            _=try Shared.enqueue(sample,source:"IEEE")
            fatalError("Mismatched source accepted")
        } catch {precondition(Shared.incoming().isEmpty)}
        print("PASS Safari inbox to native App Group, editor protection, widget digest, duplicate and wrong-source import")
        try await verifyExtensionDelivery(deck)
        try await waitFor{Shared.incoming().isEmpty && Shared.snapshot.active==3}
        try await waitForJS("records.some(p=>p.source==='IEEE' && p.number==='123') && records.length===3")
        print("PASS bundled Safari reader, IEEE All filters, native inbox, list and widget total")
        // Simulate leaving the App while the first source is still loading.
        // No external URL is loaded, even if the scheduler starts unexpectedly.
        var visits=[String]()
        deck.makeTestWeb={ source,configuration in
            visits.append(source.rawValue)
            configuration.websiteDataStore = .nonPersistent()
            let site=TestWeb(frame:CGRect(x:0,y:0,width:375,height:812),configuration:configuration)
            site.provider=source
            site.mode="reuse"
            return site
        }
        defer {deck.makeTestWeb=nil;defaults.set(0,forKey:"period")}
        for name in ["OpenReview","IEEE"] {
            defaults.set(true,forKey:"connected."+name)
            defaults.set(true,forKey:"auto."+name)
            for prefix in ["paused.","denied.","retry."]{defaults.removeObject(forKey:prefix+name)}
        }
        defaults.removeObject(forKey:"lastRun")
        defaults.set(30,forKey:"period")
        deck.activate()
        try await waitFor{visits.count==1}
        guard visits==["OpenReview"] else {throw SubmissionReadError("Incorrect scheduled source")}
        deck.pause()
        try await waitForJS("!$('sync-all').disabled")
        deck.activate()
        for _ in 0..<50 {
            if visits.count>=2 {break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        guard visits==["OpenReview","IEEE"] else {
            print("FAIL interrupted round delayed untouched source",visits)
            throw SubmissionReadError("Expected only IEEE to resume")
        }
        try await waitForJS("!$('sync-all').disabled && document.querySelector('.sync-status div:nth-child(2)').innerText.includes('已刷新')",attempts:240)
        deck.activate()
        try await Task.sleep(nanoseconds:500_000_000)
        guard visits.count==2 else {throw SubmissionReadError("Immediate duplicate refresh")}
        print("PASS interrupted round immediately resumes untouched platform without repeating first")
        defaults.set(Date().addingTimeInterval(-61),forKey:"refresh.started.OpenReview")
        deck.activate()
        try await waitFor{visits.count==3}
        try await waitForJS("!$('sync-all').disabled && document.querySelector('.sync-status div:first-child').innerText.includes('已刷新')",attempts:240)
        precondition(visits==["OpenReview","IEEE","OpenReview"])
        precondition(defaults.object(forKey:"refresh.started.OpenReview")==nil)
        print("PASS interrupted platform resumes after cooldown without reloading finished platform")
        // Use both real dashboard actions, but pages without a network connection.
        for (index,source) in [Portal.openReview,.ieee].enumerated() {
            var loads=0
            weak var pending:TestWeb?
            deck.makeTestWeb={ provider,configuration in
                precondition(provider==source)
                loads+=1
                configuration.websiteDataStore = .nonPersistent()
                let site=TestWeb(frame:CGRect(x:0,y:0,width:375,height:812),configuration:configuration)
                site.provider=source;site.mode="verify"
                pending=site
                return site
            }
            RefreshSchedule(defaults:defaults).reset(source.rawValue)
            deck.activate()
            let row=".sync-status div:nth-child("+String(index+1)+")"
            try await waitForJS("!$('sync-all').disabled && !!document.querySelector('"+row+" .sync-link')",attempts:180)
            guard let site=pending,site.superview==nil,site.navigationDelegate != nil else {
                throw SubmissionReadError("Lost verification while dashboard visible")
            }
            _=try await site.evaluateJavaScript("window.originalChallenge=1")
            _=try await home.evaluateJavaScript("document.querySelector('"+row+" .sync-link').click()")
            try await waitFor{site.superview===stack && home.isHidden}
            let original=try await site.evaluateJavaScript("window.originalChallenge===1") as? Bool
            precondition(original==true && loads==1 && site.loaded.count==1)
            site.mode="reuse"
            _=site.load(URLRequest(url:URL(string:"https://example.invalid")!))
            try await waitForJS("!$('sync-all').disabled && document.querySelector('"+row+"').innerText.includes('已刷新')",attempts:240)
            precondition(!home.isHidden && site.superview==nil && !defaults.bool(forKey:"paused."+source.rawValue))
            print("PASS",source.rawValue,"resumes original challenge without reload and merges verified list")
        }


    }

    // Only the browser messaging APIs and the site HTML are fixtures. Execute the
    // bundled content and background scripts in WebKit, then the native handler.
    @MainActor private func verifyExtensionDelivery(_ deck:DeckController) async throws {
        let scripts=Bundle.main.bundleURL.appendingPathComponent("FixtureSafari")
        func source(_ name:String)throws->String{
            try String(contentsOf:scripts.appendingPathComponent(name+".js"),encoding:.utf8)
        }
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web=TestWeb(frame:deck.view.bounds,configuration:config)
        web.provider = .ieee
        web.mode="reuse"
        deck.view.addSubview(web)
        defer {web.removeFromSuperview()}
        _=web.load(URLRequest(url:URL(string:"https://ieee.submission.researchexchange.com/submission/dashboard")!))
        for _ in 0..<80 {
            if web.url != nil && !web.isLoading {break}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        let js="""
        let content,background,request,deliveries=0;
        const runtime={id:'fixture',onMessage:{addListener:f=>background=f},
          sendNativeMessage:async (id,value)=>{if(id!=='app.paperdeck.mobile')throw Error('recipient');request=value;deliveries++;return {ok:true,count:1}}};
        const browser={runtime,storage:{local:{get:async()=>({}),set:async()=>{}}}};
        (()=>{
        \(try source("background"))
        })();
        runtime.onMessage.addListener=f=>content=f;
        runtime.sendMessage=msg=>background(msg,{tab:{},id:runtime.id,frameId:0,url:location.href});
        document.querySelector('#r').addEventListener('change',()=>history.replaceState(null,'','?userRole=all&publication=all'));
        \(try source("portal"))
        \(try source("capture"))
        await content({type:'read'});
        await content({type:'read'});
        for(let i=0;i<100;i++){
          await new Promise(resolve=>setTimeout(resolve,120));
          if(!(await content({type:'status'})).active)break;
        }
        if(!location.search.includes('publication=all')||![...document.querySelectorAll('select')].every(el=>el.selectedIndex===1))
          throw Error('incomplete IEEE filters');
        if(!request||deliveries!==1)throw Error((await content({type:'status'})).message);
        return request;
        """
        guard let request=try await web.callAsyncJavaScript(js,arguments:[:],in:nil,contentWorld:.page) as? [String:Any] else {
            throw SubmissionReadError("Missing extension request")
        }
        let result=SafariWebExtensionHandler.importList(request)
        precondition(result["count"] as? Int==1 && Shared.incoming().count==1)
        let invalid=SafariWebExtensionHandler.importList(["source":"IEEE","payload":#"{"rows":[{"source":"IEEE","title":"  "}]}"#])
        precondition(invalid["reason"] as? String=="invalid" && Shared.incoming().count==1)
        deck.activate()
    }
}
@MainActor private final class OfflineQuery:WKWebView {
    var loads=0
    override func load(_ request:URLRequest)->WKNavigation? {
        loads+=1
        precondition(request.url==ElsevierLinks.query)
        if loads==1 {
            navigationDelegate?.webView?(self,didFailProvisionalNavigation:nil,withError:URLError(.notConnectedToInternet))
        }else{
            navigationDelegate?.webViewWebContentProcessDidTerminate?(self)
        }
        return nil
    }
}
#endif
