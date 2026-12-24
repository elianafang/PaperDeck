import Foundation
import WebKit

// One instance per refresh. Only the in-app browser may receive a secret.
@MainActor
final class PortalRun: NSObject, WKNavigationDelegate {
    let source:Portal
    private let root:URL
    private let defaults:UserDefaults
    private let resources:URL
    private var page=0, loaded=false
    private var failure:String?
    private(set) var attempted=false
    private var pauseKey:String {"paused."+source.rawValue}
    private var retryKey:String {"retry."+source.rawValue}
    init(_ source:Portal, assets:URL, defaults:UserDefaults = .standard) {
        self.source=source;self.resources=assets;self.defaults=defaults
        root=URL(string:source == .openReview ? "https://openreview.net/" : "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all")!
    }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        guard let frame=action.targetFrame,let url=action.request.url,url.scheme=="https" else {decisionHandler(.cancel);return}
        if frame.isMainFrame {
            guard source.permits(url) else {failure="请在官网完成登录";decisionHandler(.cancel);return}
            page+=1;loaded=false
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,decidePolicyFor response:WKNavigationResponse, decisionHandler:@escaping (WKNavigationResponsePolicy)->Void){
        if response.isForMainFrame,let http=response.response as? HTTPURLResponse {
            guard let url=http.url,source.permits(url) else {failure="登录跳转需要确认";decisionHandler(.cancel);return}
            if http.statusCode==429 {failure=limit(http.value(forHTTPHeaderField:"Retry-After"));decisionHandler(.cancel);return}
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
    func run(in web:WKWebView, account:AccountSecret?) async throws -> String {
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
        web.navigationDelegate=self
        defer {web.stopLoading();web.navigationDelegate=nil}
        var login=false,recovered=false,submitted=Date.distantFuture
        let deadline=Date().addingTimeInterval(95)
        web.load(URLRequest(url:root))
        while Date()<deadline {
            try await Task.sleep(nanoseconds:750_000_000)
            if let failure {throw SubmissionReadError(failure)}
            guard loaded,!web.isLoading,let url=web.url,source.permits(url) else {continue}
            let original=page
            let mode=try? await web.evaluateJavaScript(probe) as? String
            guard page==original,!Task.isCancelled,web.url==url else {continue}
            switch mode {
            case "read":
                let state=try? await web.evaluateJavaScript(ready) as? String
                if state=="limit"{throw SubmissionReadError(limit(nil))}
                guard state=="ready",page==original,!Task.isCancelled else {continue}
                let raw=try await web.evaluateJavaScript(reader) as? String
                guard page==original,let raw,!raw.isEmpty else {continue}
                let bytes=Data(raw.utf8)
                if let obj=try JSONSerialization.jsonObject(with:bytes) as? [String:Any], let error=obj["error"] as? String {
                    if obj["limited"] as? Bool==true || error.contains("限流"){throw SubmissionReadError(limit(obj["retry"] as? String))}
                    throw SubmissionReadError("未读取到列表，请在官网确认")
                }
                _=try Shared.validate(bytes,source:source.rawValue)
                defaults.removeObject(forKey:pauseKey)
                return raw
            case "login":
                guard !login,!attempted else {throw SubmissionReadError("请在官网确认登录")}
                login=true;web.load(URLRequest(url:root.appendingPathComponent("login")))
            case "home":
                if !recovered {recovered=true; web.load(URLRequest(url:root))}
            case "credentials":
                if attempted && Date().timeIntervalSince(submitted)<15 {continue}
                guard !attempted,!defaults.bool(forKey:pauseKey),let account,source.passwordPage(url)
                else {throw SubmissionReadError("请在官网完成登录或检查账号设置")}
                try Task.checkCancellation()
                attempted=true;submitted=Date()
                defaults.set(true,forKey:pauseKey)
                let result=try? await web.callAsyncJavaScript("return "+fill,
                    arguments:["credential":["username":account.account,"password":account.password]],
                    in:nil,contentWorld:.defaultClient) as? String
                if page==original && result != "sent" {throw SubmissionReadError("请在官网完成登录")}
            case "limit":throw SubmissionReadError(limit(nil))
            case "denied","verify","manual":
                defaults.set(true,forKey:pauseKey)
                throw SubmissionReadError(mode=="denied" ? "请检查账号和密码":"请在官网完成验证")
            default:
                if attempted && source == .ieee && !recovered && Date().timeIntervalSince(submitted)>15 {
                    recovered=true;web.load(URLRequest(url:root))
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
    func read(in web:WKWebView,assets:URL) async throws -> [String:Any] {
        if Self.limited(defaults){throw SubmissionReadError("Elsevier 官网限流，稍后重试")}
        let ready=try String(contentsOf:assets.appendingPathComponent("ready.js"),encoding:.utf8)
        let reader=try String(contentsOf:assets.appendingPathComponent("reader.js"),encoding:.utf8)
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
