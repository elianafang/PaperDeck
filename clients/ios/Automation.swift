import Foundation
import WebKit
#if os(iOS)
import UIKit

// Keep the portal in the window so WebKit can finish navigation. The opaque
// layer covers the whole screen, including safe areas and scroll bounce.
@MainActor
final class PortalBackdrop:UIView {
    func install(in container:UIView) {
        backgroundColor=UIColor(red:8/255,green:8/255,blue:9/255,alpha:1)
        container.backgroundColor=backgroundColor
        isOpaque=true
        isUserInteractionEnabled=false
        frame=container.bounds
        autoresizingMask=[.flexibleWidth,.flexibleHeight]
        container.addSubview(self)
    }
    func placeBehind(_ web:WKWebView) {
        guard let container=superview else {return}
        web.isUserInteractionEnabled=false
        web.accessibilityElementsHidden=true
        web.frame=container.bounds
        web.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        container.insertSubview(web,belowSubview:self)
    }
}
#endif
#if targetEnvironment(simulator)
import OSLog
private let flowLog=Logger(subsystem:"app.paperdeck.mobile",category:"RefreshTest")
#endif

enum CookieChoice {
    static let key="allowCookieBanners"
    static func configure(_ web:WKWebView,assets:URL,defaults:UserDefaults = .standard){
        guard defaults.bool(forKey:key),
              let code=try? String(contentsOf:assets.appendingPathComponent("cookie-consent.js"),encoding:.utf8) else {return}
        // A short observer handles asynchronous consent managers, including SSO redirects.
        let observer="""
        (() => {
           if (location.hostname==='orcid.org' || location.pathname.includes('/orcid/')) return;
           const accept=()=>\(code.trimmingCharacters(in:.whitespacesAndNewlines));
           if (accept()) return;
           const timer=setInterval(()=>{if(accept())clearInterval(timer)},500);
           setTimeout(()=>clearInterval(timer),30000);
        })()
        """
        web.configuration.userContentController.addUserScript(WKUserScript(source:observer,injectionTime:.atDocumentEnd,forMainFrameOnly:true,in:.defaultClient))
    }
}

// One instance per refresh. Only the in-app browser may receive a secret.
@MainActor
final class PortalRun: NSObject, WKNavigationDelegate {
    let source:Portal
    let profileKey:String
    let root:URL
    var presentPage:((String,String)->Void)?
    var presentLoginFailure:((String,String)->Void)?
    private(set) var showingPage=false
    private(set) var pendingVerification=false
    private var closed=false
    private var loginFailure:String?
    private var limitedMessage:String?
    #if targetEnvironment(simulator)
    var retryAfterUnlock=false
    #endif
    func dismiss(){closed=true}
    private var deniedKey:String {"denied."+profileKey}
    private var currentHost=""
    private var note=""
    private func show(_ message:String) throws {
        guard let presentPage else {throw SubmissionReadError(message)}
        if !showingPage || note != message {
            note=message;showingPage=true;presentPage(message,currentHost)
        }
    }
    private let defaults:UserDefaults
    private let resources:URL
    private var page=0, loaded=false
    private var failure:String?
    private(set) var attempted=false
    private var usingORCID=false
    private func interactiveRoute(_ url:URL) -> Bool {
        showingPage && presentPage != nil && source.isORCIDRoute(url)
    }
    private var pauseKey:String {"paused."+profileKey}
    private var retryKey:String {"retry."+source.rawValue}
    init(_ source:Portal, assets:URL, profile:String?=nil, defaults:UserDefaults = .standard) {
        self.source=source;profileKey=profile ?? source.rawValue;self.resources=assets;self.defaults=defaults
        root=source.authorDashboard ?? URL(string:source == .springer ? "https://link.springernature.com/home/" : source == .openReview ? "https://openreview.net/" : "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all")!
    }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        guard let frame=action.targetFrame,let url=action.request.url,url.scheme=="https" else {decisionHandler(.cancel);return}
        if frame.isMainFrame {
            if source.isORCIDRoute(url) {
                guard interactiveRoute(url) else {failure="请在官网完成 ORCID 登录";decisionHandler(.cancel);return}
                usingORCID=true
                note="请在 ORCID 官网完成登录与授权"
            } else if !source.permits(url) {
                failure="请在官网完成登录";decisionHandler(.cancel);return
            }
            page+=1;loaded=false
            currentHost=url.host ?? ""
            if showingPage {presentPage?(note,currentHost)}
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,decidePolicyFor response:WKNavigationResponse, decisionHandler:@escaping (WKNavigationResponsePolicy)->Void){
        if response.isForMainFrame,let http=response.response as? HTTPURLResponse {
            guard let url=http.url,source.permits(url) || interactiveRoute(url) else {failure="登录跳转需要确认";decisionHandler(.cancel);return}
            if http.statusCode==429 {
                let message=limit(http.value(forHTTPHeaderField:"Retry-After"))
                if presentPage != nil {limitedMessage=message}
                else {failure=message;decisionHandler(.cancel);return}
            }
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){loaded=true}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled && failure==nil {failure="网络连接失败"}
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled && failure==nil {failure="页面加载失败"}
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){failure="页面已关闭，请重试"}
    private func limit(_ header:String?)->String {
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX")
        fmt.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
        let interval=Double(header ?? "") ?? fmt.date(from:header ?? "")?.timeIntervalSinceNow ?? 300
        defaults.set(Date().addingTimeInterval(max(interval,30)),forKey:retryKey)
        if attempted {defaults.removeObject(forKey:pauseKey)}
        return "官网限流，稍后重试"
    }
    func run(in web:WKWebView, account:AccountSecret?, interactive:Bool=false, visible:Bool=false) async throws -> String {
        if let until=defaults.object(forKey:retryKey) as? Date,until>Date() {
            throw SubmissionReadError("官网限流至 "+until.formatted(date:.abbreviated,time:.shortened))
        }
        let token=UUID().uuidString
        func script(_ name:String)throws->String{
            try String(contentsOf:resources.appendingPathComponent(name+".js"),encoding:.utf8)
                .replacingOccurrences(of:"__PROVIDER__",with:source.rawValue)
                .replacingOccurrences(of:"__RUN_ID__",with:token)
        }
        let probe=try script("probe"), reader=try script("reader"), ready=try script("ready")
        let fill=try script("fill").replacingOccurrences(of:"__CREDENTIAL__",with:"credential")
        let resuming=pendingVerification
        pendingVerification=false
        if resuming {
            guard interactive,web.navigationDelegate === self,let url=web.url,source.permits(url),
                  failure==nil else {throw SubmissionReadError("验证页已失效，请重新打开官网")}
        } else {
            CookieChoice.configure(web,assets:resources,defaults:defaults)
            web.navigationDelegate=self
        }
        defer {
            // Keep navigation restrictions active while the challenge is parked.
            if !pendingVerification {web.stopLoading();web.navigationDelegate=nil}
        }
        var login=false,identified=false,recovered=false,submitted=Date.distantFuture
        var deadline=Date().addingTimeInterval(95)
        var waitSince=Date(), previous="", previousPage=0
        var extended=false
        var previouslyDenied=defaults.bool(forKey:deniedKey)
        #if targetEnvironment(simulator)
        // The user explicitly requested one new test on this simulator.
        if retryAfterUnlock && source == .ieee && visible && interactive {previouslyDenied=false}
        retryAfterUnlock=false
        #endif
        let maySubmit = !resuming && account != nil && !previouslyDenied &&
            (interactive || !defaults.bool(forKey:pauseKey))
        if resuming {
            try show("请在官网完成验证，完成后自动读取")
        } else {
            currentHost=root.host ?? ""
            if visible {try show("正在连接 "+source.rawValue)}
            web.load(URLRequest(url:root))
        }
        while Date()<deadline || (showingPage && (loginFailure != nil || limitedMessage != nil)) {
            try await Task.sleep(nanoseconds:750_000_000)
            if closed {throw SubmissionReadError(limitedMessage ?? loginFailure ?? "已关闭官网，点连接继续")}
            if let failure {throw SubmissionReadError(limitedMessage ?? failure)}
            if let limitedMessage {try show(limitedMessage);continue}
            if showingPage && !extended {deadline=Date().addingTimeInterval(600);extended=true}
            #if os(iOS)
            if web.window?.windowScene?.activationState == .background { continue }
            #endif
            guard loaded,!web.isLoading,let url=web.url else {continue}
            if source.isORCIDRoute(url) {
                try show("请在 ORCID 官网完成登录与授权")
                continue
            }
            guard source.permits(url) else {continue}
            if usingORCID && url.host != root.host {
                try show("请完成官网登录，返回作者投稿列表后自动读取")
                continue
            }
            let original=page
            let mode=(try? await web.callAsyncJavaScript("return "+probe,arguments:["manualOnly":loginFailure != nil || attempted],in:nil,contentWorld:.defaultClient) as? String) ?? "wait"
            guard page==original,!Task.isCancelled,web.url==url else {continue}
            if mode != previous || page != previousPage {
                waitSince=Date();previous=mode;previousPage=page
                #if targetEnvironment(simulator)
                let registration=url.path=="/profile/public/createwebaccount/showCreateAccount.html"
                let step=source.passwordPage(url) ? "signin" : url.host==root.host ? "portal":registration ? "registration":"sso"
                let kind=["login","credentials","wait","manual","verify","read","denied","failed","locked","home","limit","blocked"].contains(mode) ? mode:"unknown"
                flowLog.notice("\(self.source.rawValue,privacy:.public) stage=\(step,privacy:.public) state=\(kind,privacy:.public)")
                #endif
            }
            let elapsed=Date().timeIntervalSince(waitSince)
            // Keep the actual failed response visible. Only the user can navigate
            // away now. Continue observing a manual verification or a successful login.
            if let loginFailure, !["read","home","verify","blocked","limit","denied","locked","failed"].contains(mode) {
                try show(loginFailure);continue
            }
            switch mode {
            case "read":
                if showingPage && elapsed<=14 {try show("正在确认投稿列表…")}
                let state=try? await web.evaluateJavaScript(ready) as? String
                if state=="limit"{limitedMessage=limit(nil);continue}
                if state != "ready" && elapsed > 14 && interactive {try show("请确认官网的投稿列表")}
                guard state=="ready",page==original,!Task.isCancelled,!closed else {continue}
                let raw=try await web.evaluateJavaScript(reader) as? String
                guard page==original,let raw,!raw.isEmpty else {continue}
                let bytes=Data(raw.utf8)
                if let obj=try JSONSerialization.jsonObject(with:bytes) as? [String:Any], let error=obj["error"] as? String {
                    if obj["limited"] as? Bool==true || error.contains("限流"){limitedMessage=limit(obj["retry"] as? String);continue}
                    throw SubmissionReadError("未读取到列表，请在官网确认")
                }
                _=try Shared.validate(bytes,source:source.rawValue)
                defaults.removeObject(forKey:pauseKey)
                defaults.removeObject(forKey:deniedKey)
                return raw
            case "login":
                if login || attempted {
                    if elapsed>3 {try show("请确认官网登录状态")}
                    continue
                }
                login=true;web.load(URLRequest(url:root.appendingPathComponent("login")))
            case "home":
                if !recovered {recovered=true; web.load(URLRequest(url:root))}
            case "identify":
                guard source == .springer || source == .wiley, !identified,!attempted,!usingORCID,maySubmit,let account,source.passwordPage(url),web.url==url else {
                    if elapsed>8 {try show("请在官网确认 "+source.rawValue+" 账号")}
                    continue
                }
                identified=true
                defaults.set(true,forKey:pauseKey)
                _=try? await web.callAsyncJavaScript("return "+fill,
                    arguments:["credential":["username":account.account,"password":""]],
                    in:nil,contentWorld:.defaultClient)
            case "credentials":
                if attempted {
                    if Date().timeIntervalSince(submitted)>10 {try show("请在官网确认登录，未重复提交")}
                    continue
                }
                guard !usingORCID,maySubmit,let account,source.passwordPage(url) else {
                    try show("请在官网完成登录或检查账号设置");continue
                }
                try Task.checkCancellation()
                guard !closed,web.url==url,!web.isLoading else {continue}
                if showingPage {try show("正在自动登录…")}
                attempted=true;submitted=Date()
                defaults.set(true,forKey:pauseKey)
                let result=try? await web.callAsyncJavaScript("return "+fill,
                    arguments:["credential":["username":account.account,"password":account.password]],
                    in:nil,contentWorld:.defaultClient) as? String
                #if targetEnvironment(simulator)
                let outcome=result=="submitted" ? "clicked" : page != original || web.isLoading ? "navigated" : "unconfirmed"
                flowLog.notice("\(self.source.rawValue,privacy:.public) submit=\(outcome,privacy:.public)")
                #endif
                if page==original && result != "submitted" && !web.isLoading {
                    try show("请在官网登录，已保留表单内容")
                }
            case "limit":limitedMessage=limit(nil)
            case "denied","locked","failed":
                defaults.set(true,forKey:pauseKey)
                defaults.set(true,forKey:deniedKey)
                let reason=mode=="locked" ? "账号已锁定" : mode=="denied" ? "请检查账号和密码" : "登录未成功"
                let message=reason+"，已停止自动提交"
                loginFailure=message
                if presentPage==nil && attempted {presentPage=presentLoginFailure}
                try show(message)
            case "verify","manual","blocked":
                // During the redirect our just-filled form is still non-empty.
                if mode=="manual" && attempted && Date().timeIntervalSince(submitted)<5 {continue}
                defaults.set(true,forKey:pauseKey)
                if mode=="verify" {
                    pendingVerification = !interactive && presentPage==nil
                    try show("请在官网完成验证，完成后自动读取")
                }
                else if mode=="blocked" {try show("官网限制访问，请查看提示")}
                else {try show("请在官网登录，已保留表单内容")}
            default:
                // A blank SSO handoff can stall even after the status page was presented.
                // Only re-open the list once, never submit the login form again.
                let handoff=["ieee-rex.scienceconnect.io","scienceconnect.io"].contains(url.host ?? "")
                if attempted && source == .ieee && !recovered && mode=="wait" && elapsed>15 &&
                    (!showingPage || handoff) && Date().timeIntervalSince(submitted)>15 {
                    if showingPage {
                        let blank=try? await web.evaluateJavaScript("""
                        !document.querySelector('input:not([type=hidden]),iframe,button,form,[role=alert]') &&
                        /^(login|logging in|redirecting|please wait)?[. …]*$/i.test(document.body.innerText.trim())
                        """) as? Bool
                        guard blank==true,page==original,web.url==url,!web.isLoading else {continue}
                    }
                    recovered=true;web.load(URLRequest(url:root))
                } else if elapsed>8 && interactive && !showingPage {
                    try show("请确认官网提示，登录后自动读取")
                }
            }
        }
        throw SubmissionReadError("等待超时，请在官网确认")
    }
}

// Treat the UUID as a private capability. Neither the vault nor the WKWebView
// accepts arbitrary saved URLs, and the reader returns only manuscript fields.
@MainActor
final class TrackerRun: NSObject, WKNavigationDelegate {
    private let id: UUID
    private let defaults:UserDefaults
    private var failure:String?
    private var loaded=false
    private static let retryKey="retry.Elsevier"
    static func identifier(_ text:String)->UUID? {
        guard let url=URLComponents(string:text.trimmingCharacters(in:.whitespacesAndNewlines)),
              url.scheme?.lowercased()=="https",url.host?.lowercased()=="track.authorhub.elsevier.com",
              url.user==nil,url.password==nil,url.port==nil || url.port==443,
              url.path=="/" || url.path=="",
              let items=url.queryItems?.filter({$0.name=="uuid"}),items.count==1,
              let value=items.first?.value else {return nil}
        return UUID(uuidString:value)
    }
    init(id:UUID, defaults:UserDefaults = .standard){self.id=id;self.defaults=defaults}
    static func limited(_ defaults:UserDefaults = .standard) -> Bool {
        (defaults.object(forKey:retryKey) as? Date ?? .distantPast)>Date()
    }
    private func throttle(_ raw:String?=nil) {
        let format=DateFormatter()
        format.locale=Locale(identifier:"en_US_POSIX")
        format.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
        let seconds=Double(raw ?? "") ?? format.date(from:raw ?? "")?.timeIntervalSinceNow ?? 300
        defaults.set(Date().addingTimeInterval(max(30,seconds)),forKey:Self.retryKey)
        failure="Elsevier 官网限流，稍后重试"
    }
    private func allowed(_ url:URL?)->Bool {
        guard let url else {return false}
        return Self.identifier(url.absoluteString)==id
    }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        guard let frame=action.targetFrame,frame.isMainFrame else {decisionHandler(.cancel);return}
        guard allowed(action.request.url) else {failure="追踪页跳转异常";decisionHandler(.cancel);return}
        loaded=false;decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,decidePolicyFor response:WKNavigationResponse,
                 decisionHandler:@escaping (WKNavigationResponsePolicy)->Void) {
        guard response.isForMainFrame,allowed(response.response.url) else {decisionHandler(.cancel);return}
        if let http=response.response as? HTTPURLResponse,http.statusCode>=400 {
            if http.statusCode==429 {throttle(http.value(forHTTPHeaderField:"Retry-After"))}
            else {failure="追踪页无法访问"}
            decisionHandler(.cancel);return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){loaded=true}
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        if failure==nil {failure="追踪页加载失败"}
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if failure==nil {failure="无法连接追踪页"}
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){
        if failure==nil {failure="追踪页面已关闭，请重试"}
    }
    func read(in web:WKWebView,assets:URL) async throws -> [String:Any] {
        if Self.limited(defaults){throw SubmissionReadError("Elsevier 官网限流，稍后重试")}
        let ready=try String(contentsOf:assets.appendingPathComponent("ready.js"),encoding:.utf8)
        let reader=try String(contentsOf:assets.appendingPathComponent("reader.js"),encoding:.utf8)
        CookieChoice.configure(web,assets:assets,defaults:defaults)
        let url=URL(string:"https://track.authorhub.elsevier.com/?uuid="+id.uuidString.lowercased())!
        try Task.checkCancellation()
        web.navigationDelegate=self
        defer {web.stopLoading();web.navigationDelegate=nil}
        web.load(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20))
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds:500_000_000)
            if let failure {throw SubmissionReadError(failure)}
            guard loaded,!web.isLoading,allowed(web.url) else {continue}
            let mode=try await web.evaluateJavaScript(ready) as? String
            if mode=="limit"{throttle();throw SubmissionReadError("Elsevier 官网限流，稍后重试")}
            guard mode=="ready",allowed(web.url),!web.isLoading else {continue}
            guard let raw=try await web.evaluateJavaScript(reader) as? String,!raw.isEmpty else {continue}
            guard allowed(web.url),let payload=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
                  let rows=payload["rows"] as? [[String:Any]], rows.count==1,
                  let row=rows.first,row["source"] as? String=="Elsevier" else {
                throw SubmissionReadError("未找到稿件，请检查链接")
            }
            return row
        }
        throw SubmissionReadError("等待 Elsevier 追踪页超时")
    }
}

// Enrich a list that has already been saved. Never sign in from an overview,
// follow redirects to another paper, or use guessed submission addresses.
@MainActor
final class IEEEOverviewReader:NSObject,WKNavigationDelegate {
    private var target:URL?
    private var stopped=false
    private var ready=false
    private(set) var limited=false
    static func board(_ url:URL)->String? {
        guard url.scheme=="https",url.host=="ieee.submission.researchexchange.com",
              url.port==nil,url.user==nil,url.password==nil,url.query==nil,url.fragment==nil,
              url.path.range(of:#"^/submission/submissionBoard/[A-Za-z0-9_-]+/([A-Za-z0-9_-]+/)*finalReview$"#,options:.regularExpression) != nil
        else {return nil}
        return url.pathComponents[3]
    }
    func webView(_ web:WKWebView,decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        guard action.targetFrame?.isMainFrame==true else {decisionHandler(.cancel);return}
        guard action.request.url==target,action.request.httpMethod=="GET" else {
            stopped=true;decisionHandler(.cancel);return
        }
        decisionHandler(.allow)
    }
    func webView(_ web:WKWebView,decidePolicyFor response:WKNavigationResponse,
                 decisionHandler:@escaping (WKNavigationResponsePolicy)->Void){
        if let http=response.response as? HTTPURLResponse {
            limited=http.statusCode==429
            if !(200..<300).contains(http.statusCode) || http.url != target {stopped=true}
        }
        decisionHandler(stopped ? .cancel:.allow)
    }
    func webView(_ web:WKWebView,didFinish navigation:WKNavigation!){ready=web.url==target}
    func webViewWebContentProcessDidTerminate(_ web:WKWebView){stopped=true}
    func webView(_ web:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        if (error as? URLError)?.code != .cancelled {stopped=true}
    }
    func webView(_ web:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as? URLError)?.code != .cancelled {stopped=true}
    }
    func read(web:WKWebView,home:WKWebView,payload:String,assets:URL) async -> Int {
        guard let dashboard=web.url,dashboard.scheme=="https",dashboard.host=="ieee.submission.researchexchange.com",
              dashboard.path.hasPrefix("/submission/dashboard"),
              let jobs=try? await home.callAsyncJavaScript("return window.missingIEEEAuthors(payload)",
                    arguments:["payload":payload],in:nil,contentWorld:.page) as? [[String:String]], !jobs.isEmpty,
              let links=try? await web.evaluateJavaScript("""
                [...document.querySelectorAll('a[href*="/submission/submissionBoard/"]')]
                   .filter(a=>/submission overview/i.test(a.innerText||a.getAttribute('aria-label')||'')).map(a=>a.href)
                """) as? [String],web.url==dashboard,
              let parser=try? String(contentsOf:assets.appendingPathComponent("ieee-overview.js"),encoding:.utf8)
        else {return 0}
        var urls=[String:URL]()
        for value in links {
            if let url=URL(string:value),let board=Self.board(url){urls[board]=url}
        }
        let script="""
        const result=\(parser);
        if(!result||result==='rate-limited')return result;
        const date=document.body.innerText.match(/(?:^|\\n)(?:Submission Date|Date Submitted|Submitted On|Original Submission Date)\\s*:?\\s*(\\d{4}-\\d{2}-\\d{2}|\\d{1,2} [a-z]{3,9} \\d{4}|[a-z]{3,9} \\d{1,2},? \\d{4})(?=\\s|$)/i)?.[1];
        const time=Date.parse(date?.includes('-')?date+'T00:00:00Z':date+' 00:00:00 UTC');
        return {byline:JSON.parse(result),date:Number.isFinite(time)?new Date(time).toISOString().slice(0,10):''};
        """
        web.navigationDelegate=self
        defer {web.stopLoading();web.navigationDelegate=nil}
        var count=0,misses=0
        for job in jobs {
            if stopped || Task.isCancelled || misses>=2 {break}
            guard let board=job["board"],let url=urls.removeValue(forKey:board),
                  let id=job["id"],let title=job["title"] else {continue}
            target=url;ready=false
            web.load(URLRequest(url:url))
            let end=Date().addingTimeInterval(12)
            misses+=1
            while !stopped && !Task.isCancelled && Date()<end {
                do {try await Task.sleep(nanoseconds:450_000_000)} catch {return count}
                guard ready,web.url==url,!stopped,
                      let result=try? await web.callAsyncJavaScript(script,arguments:[:],in:nil,contentWorld:.defaultClient),
                      web.url==url,!Task.isCancelled else {continue}
                if result as? String=="rate-limited" {limited=true;stopped=true;break}
                guard var args=result as? [String:Any],args["byline"] != nil else {continue}
                args["id"]=id;args["title"]=title
                let saved=try? await home.callAsyncJavaScript("return window.applyIEEEAuthors(id,title,byline,date)",
                    arguments:args,in:nil,contentWorld:.page)
                if saved as? Bool==true {count+=1}
                misses=0
                break
            }
            web.stopLoading()
        }
        return count
    }
}
