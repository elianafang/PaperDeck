// Run the shipping PortalRun with a WKWebView that only loads synthetic HTML.
// No user accounts, no persistent website store and no requests to the portals.
import Foundation
import WebKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@MainActor
final class TestWeb:WKWebView {
    var provider:Portal = .openReview
    var mode="login"
    var loaded=[String]()
    override func load(_ request:URLRequest)->WKNavigation? {
        let or=provider == .openReview
        let dashboard=or ? "https://openreview.net/" : "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all"
        let signin=or ? "https://openreview.net/login":"https://services10.ieee.org/idp/SSO.saml2"
        let url=mode=="reuse" ? dashboard:signin
        loaded.append(url)
        let login=or ? #"<form><input id="email-input"><input id="password-input" type="password"><button type="button" onclick="accept()">Login to OpenReview</button></form>"# :
        #"<form method="post" action="/idp/SSO.saml2" onsubmit="return false"><input name="pf.username"><input type="password" name="pf.pass"><button type="submit" onclick="accept()">Sign in</button></form>"#
        let review = #"""
        <nav><a href="/tasks">Tasks</a></nav><a href="/group?id=Example.org/Conference/Authors">Demo Authors</a>
        <script>
        document.cookie='openreview.user='+encodeURIComponent(JSON.stringify({profile:{id:'~Example1'}}))+';path=/;secure';
        window.fetch=async u=>({ok:true,status:200,json:async()=>({groups:[u.searchParams.get('id')==='demo'?{content:{submission_id:{value:'demo/sub'}}}:{domain:'demo'}],notes:[{number:42,id:'p',forum:'p',content:{title:{value:'Example conference paper'},authors:{value:['Demo']}}}]})});
        </script>
        """#
        let journal = #"""
        <h1>My Submissions</h1>
        <div><label for=p>Publication</label><select id=p><option>IEEE</option><option>All Publications</option></select></div>
        <div><label for=s>Submission Status</label><select id=s><option>Under Review</option><option>All Submission Statuses</option></select></div>
        <div><label for=r>Author Role</label><select id=r><option>Submitting Author Only</option><option>All Author Roles</option></select></div>
        <ul><li>IEEE TMM<h2>Example journal paper</h2><div>Manuscript ID: 123</div><div>Submission Status: Submitted</div></li></ul>
        """#
        let content:String
        switch mode {
        case "reuse":content=or ? review:journal
        case "limit":content="429 Too many requests"
        case "verify":content="Verification code"+login
        default:content=login+"""
        <script>
        window.attempts=0;
        function accept(){
          window.attempts++;
          const [a,p]=document.querySelectorAll('input');
          document.body.textContent=(a.value==='demo'&&p.value==='demo-pass')?'signed in':'Invalid credentials';
        }
        </script>
        """
        }
        let html="<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none';script-src 'unsafe-inline';connect-src 'none';form-action 'none'\"><body>"+content
        return loadHTMLString(html,baseURL:URL(string:url))
    }
}
@MainActor
final class TrackerWeb: WKWebView {
    var bodyText="Track your submission\nArticle Title\nDemo Paper\nSubmission status and date\nUnder Review\nManuscript Details\nManuscript number: DEMO-42\nJournal: Demo Journal"
    var loads=0
    override func load(_ request:URLRequest)->WKNavigation? {
        loads+=1
        return loadHTMLString(#"<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'"><pre>"#+bodyText+"</pre>",baseURL:request.url)
    }
}
#if os(macOS)
@main
struct Flow {
    @MainActor static func main() {
        setbuf(stdout,nil)
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {try await test()} catch {print(error);exit(1)}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+75){print("Suite timeout");exit(2)}
        app.run()
    }
    @MainActor static func test() async throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window=NSWindow(contentRect:NSRect(x:20,y:40,width:390,height:440),styleMask:[.borderless],backing:.buffered,defer:false)
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // This test has no portal network access. For a sleeping display, supply
        // the foreground condition to fixture pages only, leaving the app unchanged.
        if CommandLine.arguments.contains("--fixture-foreground"){
            print("Simulated foreground in isolated HTML fixtures")
            config.userContentController.addUserScript(WKUserScript(
                source:"Object.defineProperty(document,'hidden',{get:()=>false})",
                injectionTime:.atDocumentStart,forMainFrameOnly:true))
        }
        let web=TestWeb(frame:window.contentView!.bounds,configuration:config)
        window.contentView=web;window.ignoresMouseEvents=true;window.orderFrontRegardless()
        let suite="PaperDeck.Tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite);window.orderOut(nil)}
        let assets=URL(fileURLWithPath:CommandLine.arguments[1])
        let tmp=URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:tmp)}
        let test=AccountSecret(account:"demo",password:"demo-pass")
        let vault=try AccountVault.create("test-only",at:tmp)
        _=try vault.saving(.init(review:test,ieee:test))
        precondition((try? AccountVault.unlock("incorrect",at:tmp))==nil)
        let (_,accounts)=try AccountVault.unlock("test-only",at:tmp)
        precondition(accounts.review==test && accounts.ieee==test)
        print("PASS vault save, denial and unlock")
        for source in [Portal.openReview,.ieee] {
            web.provider=source
            for mode in ["login","reuse","verify","denied","limit"] {
                print("START",source,mode)
                let run=PortalRun(source,assets:assets,defaults:defaults)
                web.mode=mode
                let login=mode=="denied" ? AccountSecret(account:"demo",password:"wrong") : test
                let drive=Task { @MainActor in
                    for cycle in 0..<130 {
                        try await Task.sleep(nanoseconds:120_000_000)
                        if cycle==35 {
                            let debug=try? await web.evaluateJavaScript("[location.origin,location.pathname,document.hidden,document.cookie.length,document.body.innerText.slice(0,60)]")
                            print("fixture",debug ?? "nil")
                        }
                        if web.mode=="login" && run.attempted, let title=try? await web.evaluateJavaScript("document.body.innerText") as? String, title=="signed in" {
                            let attempts=try await web.evaluateJavaScript("window.attempts") as? Int
                            precondition(attempts==1)
                            web.mode="reuse"
                            _=web.load(URLRequest(url:URL(string:"https://example.invalid")!))
                        }
                    }
                    let diagnostic=try? await web.evaluateJavaScript("[location.origin,location.pathname,document.hidden,document.body.innerText.slice(0,80)]")
                    print("TIMEOUT",source,mode,diagnostic ?? "nil")
                    exit(3)
                }
                defer {drive.cancel()}
                do {
                    let raw=try await run.run(in:web,account:login)
                    guard ["login","reuse"].contains(mode),run.attempted==(mode=="login"),raw.contains("Example ") else {exit(2)}
                    if source == .ieee {
                        let ok=try await web.evaluateJavaScript("[...document.querySelectorAll('select')].every(e=>e.selectedIndex===1)") as? Bool
                        precondition(ok==true)
                    }
                }catch {
                    let msg=error.localizedDescription
                    if !(mode=="limit" && msg.contains("限流") || mode=="verify" && msg.contains("验证") || mode=="denied" && msg.contains("密码")) {
                        print("FAIL",source,mode,msg);exit(2)
                    }
                    precondition(run.attempted==(mode=="denied"))
                    defaults.removeObject(forKey:"paused."+source.rawValue)
                }
                print("PASS",source.rawValue,mode)
            }
        }
        let id=UUID()
        let address="https://track.authorhub.elsevier.com/?uuid="+id.uuidString
        precondition(TrackerRun.identifier(address)==id)
        for wrong in [address+"&uuid="+id.uuidString,address.replacingOccurrences(of:"https:",with:"http:"),
                      address.replacingOccurrences(of:".com/",with:".com.invalid/"),
                      address.replacingOccurrences(of:"https://",with:"https://name@")]{
            precondition(TrackerRun.identifier(wrong)==nil)
        }
        let (current,existing)=try AccountVault.unlock("test-only",at:tmp)
        var next=existing;next.trackers=[id]
        _=try current.saving(next)
        let protected=try Data(contentsOf:tmp)
        precondition(protected.range(of:Data(id.uuidString.utf8))==nil)
        let (_,check)=try AccountVault.unlock("test-only",at:tmp)
        precondition(check.trackers==[id] && check.ieee==test && check.review==test)
        print("PASS Elsevier encrypted storage, previous vault and URL restrictions")
        let tracker=TrackerWeb(frame:window.contentView!.bounds,configuration:config)
        window.contentView=tracker
        let row=try await TrackerRun(id:id,defaults:defaults).read(in:tracker,assets:assets)
        precondition(row["number"] as? String=="DEMO-42" && row["source"] as? String=="Elsevier")
        let report=try JSONSerialization.data(withJSONObject:row)
        precondition(!String(decoding:report,as:UTF8.self).lowercased().contains(id.uuidString.lowercased()))
        print("PASS Elsevier synthetic list and private URL exclusion")
        for (index,message) in ["Submission not found","429 Too many requests","Track your submission"].enumerated() {
            tracker.bodyText=message
            do {
                _=try await TrackerRun(id:id,defaults:defaults).read(in:tracker,assets:assets)
                fatalError("Unexpected successful read")
            } catch {
                precondition(error.localizedDescription.contains(index==0 ? "未找到":"限流"))
            }
        }
        precondition(tracker.loads==3)
        print("PASS Elsevier expired link, limit and cooldown without second request")
        exit(0)
    }
}
#endif
