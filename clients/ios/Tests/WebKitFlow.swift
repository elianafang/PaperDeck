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
        let sn=provider == .springer
        let dashboard=provider.authorDashboard?.absoluteString ?? (sn ? "https://link.springernature.com/home/" : or ? "https://openreview.net/" : "https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all")
        let signin=provider == .taylor ? "https://accounts.taylorfrancis.com/identity/#/login" :
            provider == .frontiers ? "https://www.frontiersin.org/people/login" :
            provider == .wiley ? "https://wiley.scienceconnect.io/login" : sn ? "https://idp.springernature.com/auth/personal/springernature" : or ? "https://openreview.net/login":"https://services10.ieee.org/idp/SSO.saml2"
        let url=provider == .bmj ? request.url!.absoluteString : mode=="orcid" ? "https://orcid.org/signin" : mode=="signup" ? "https://www.ieee.org/profile/public/createwebaccount/showCreateAccount.html" : mode=="reuse" ? dashboard:signin
        loaded.append(url)
        var login=sn ? #"<h1>Log in</h1><form method="post" action="/auth/personal" onsubmit="accept();return false"><input type="email"><input type="password"><button>Log in</button></form>"# : or ? #"<form><input id="email-input"><input id="password-input" type="password"><button type="button" onclick="accept()">Login to OpenReview</button></form>"# :
        #"<form method="post" action="/idp/SSO.saml2" onsubmit="return false"><input name="pf.username"><input type="password" name="pf.pass"><button type="submit" onclick="accept()">Sign in</button></form><a href="/help">Unable to sign in?</a><a href="/recovery">Unable to sign in</a>"#
        if provider == .taylor {
            login = #"<form onsubmit="accept();return false"><input name="inputEmail" id="inputEmail"><input name="password" type="password"><button type="submit" id="loginBtn">Login</button></form>"#
        } else if provider == .frontiers {
            login = #"<form onsubmit="accept();return false"><input name="emailAddress"><input name="password" type="password"><button type="submit" id="button-login">Log in with email</button></form>"#
        } else if provider == .wiley {
            login = ##"""
            <iframe hidden></iframe><form action="#" onsubmit="identify(this);return false"><input type="email" name="email" id="email-input"><button id="sign-in-btn" type="submit">继续</button></form>
            <script>
            function identify(form) {
              if(form.querySelector('input').value!=='demo@example.invalid'||window.identitySent)return;
              window.identitySent=true;
              form.outerHTML='<form action="#" onsubmit="accept();return false"><input name="email" type="hidden" value="demo@example.invalid"><input type="password"><button type="submit">Sign in</button></form>';
            }
            </script>
            """##
        }
        let review = #"""
        <nav><a href="/tasks">Tasks</a></nav><a href="/group?id=Example.org/Conference/Authors">Demo Authors</a>
        <script>
        document.cookie='openreview.user='+encodeURIComponent(JSON.stringify({profile:{id:'~Example1'}}))+';path=/;secure';
        window.fetch=async u=>({ok:true,status:200,json:async()=>({groups:[u.searchParams.get('id')==='demo'?{content:{submission_id:{value:'demo/sub'}}}:{domain:'demo'}],notes:[{number:42,id:'p',forum:'p',content:{title:{value:'Example conference paper'},authors:{value:['Demo']}}}]})});
        </script>
        """#
        let journal = #"""
        <aside>Your browser is not supported</aside><h1>My Submissions</h1>
        <div><label for=p>Publication</label><select id=p><option>IEEE</option><option>All Publications</option></select></div>
        <div><label for=s>Submission Status</label><select id=s><option>Under Review</option><option>All Submission Statuses</option></select></div>
        <div><label for=r>Author Role</label><select id=r><option>Submitting Author Only</option><option>All Author Roles</option></select></div>
        <ul><li>IEEE TMM<h2>Example journal paper</h2><div>Manuscript ID: 123</div><div>Submission Status: Submitted</div></li></ul>
        """#
        let content:String
        switch mode {
        case "signup":content = #"<div>Registration CAPTCHA</div><a href="/signin" onclick="window.visits=(window.visits||0)+1;return false">Sign in</a>"#
        case "bmj-id":
            content = "<main><h1 id='msId'>"+request.url!.lastPathComponent+"</h1><div class='manuscriptDetailsContainer'><span class='detailLabel'>Status:</span><span class='detailValue'>Under review</span></div></main>"
        case "bmj-history":
            content = #"<main><ul class="articleListItems"><li class="cards"><div class="cards-item"><span class="cards-title">Manuscript ID</span><p class="cards-details">bmj-2025-123456</p></div><div class="cards-item"><span class="cards-title">Journal</span><p class="cards-details">The BMJ</p></div><div class="cards-item"><span class="cards-title">Manuscript title</span><p class="cards-details">Example article</p></div><div class="cards-item"><span class="cards-title">5 May 2026</span><p class="cards-details">Accepted</p></div></li></ul></main>"#
        case "reuse" where provider == .frontiers:
            content = #"<main><button role="tab" aria-selected="true">My Submissions</button><article data-manuscript-id="121"><h3>Example publisher paper</h3><p>Frontiers in Neuroscience</p><p>Interactive Review</p></article></main>"#
        case "reuse" where provider.usesAuthorDashboard:
            content = #"<h1>My submissions (1)</h1><table><thead><tr><th>Submission ID</th><th>Article title</th><th>Journal</th><th>Status</th></tr></thead><tbody><tr><td>F-12</td><td>Example publisher paper</td><td>Journal A</td><td>With Editor</td></tr></tbody></table>"#
        case "reuse":content=sn ? #"<main><h2>Your research</h2><button aria-controls="submitted" role="tab" aria-selected="true">Submitted (1)</button><section id="submitted"><article><h3>Example Springer paper</h3><div>Journal: Sample journal</div><p>Manuscript ID: X-01</p><p>Submission status: Under review</p></article></section></main>"# : or ? review:journal
        case "limit":content="429 Too many requests"
        case "verify":content="Verification code"+login
        default:content=(mode=="prompt" ? #"<div role="dialog" id="cookie-banner">We use cookies<button id="accept" onclick="this.parentNode.remove()">Accept all cookies</button></div><div role="dialog">User agreement<button onclick="window.bad=true">Accept</button></div>"# : "")+login+"""
        <script>
        window.attempts=0;
        function accept(){
          window.attempts++;
          window.cookieAccepted=!document.getElementById('cookie-banner');
          const [a,p]=document.querySelectorAll('input');
          if((a.value==='demo'||a.value==='demo@example.invalid')&&p.value==='demo-pass') document.body.textContent='signed in';
          else document.body.innerHTML='<div role="alert">Invalid credentials</div><a href="/help">Unable to sign in?</a>';
        }
        </script>
        """
        }
        let html="<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none';script-src 'unsafe-inline';connect-src 'none';form-action 'none'\"><body>"+content
        return loadHTMLString(html,baseURL:URL(string:url))
    }
}
#if os(macOS)
@main
#endif
struct Flow {
    #if os(macOS)
    @MainActor static func main() {
        setbuf(stdout,nil)
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {try await test();exit(0)} catch {print(error);exit(1)}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+75){print("Suite timeout");exit(2)}
        app.run()
    }
    @MainActor static func test() async throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window=NSWindow(contentRect:NSRect(x:20,y:40,width:390,height:440),styleMask:[.borderless],backing:.buffered,defer:false)
        defer {window.orderOut(nil)}
        let assets=URL(fileURLWithPath:CommandLine.arguments[1])
        try await run(bounds:window.contentView!.bounds, assets:assets, temp:URL(fileURLWithPath:CommandLine.arguments[2])) { view in
            window.contentView=view;window.ignoresMouseEvents=true;window.orderFrontRegardless()
        }
    }
    #endif
    @MainActor static func run(bounds:CGRect,assets:URL,temp:URL,show:(WKWebView)->Void) async throws {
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
        let testURL="https://ieee.submission.researchexchange.com/submission/submissionBoard/id-7/finalReview"
        for bad in [testURL+"?edit=1",testURL+"/edit",testURL.replacingOccurrences(of:"https:",with:"http:"),testURL.replacingOccurrences(of:".com/",with:".com.example/")] {
            precondition(IEEEOverviewReader.board(URL(string:bad)!)==nil)
        }
        let overview=OverviewFixture(frame:bounds,configuration:config)
        show(overview)
        let home=WKWebView(frame:bounds,configuration:config)
        let ui=assets.appendingPathComponent("ui")
        home.loadFileURL(ui.appendingPathComponent("index.html"),allowingReadAccessTo:ui)
        overview.loadHTMLString("<a href='\(testURL)'>Submission Overview</a>",baseURL:URL(string:"https://ieee.submission.researchexchange.com/submission/dashboard"))
        for _ in 0..<100 {
            if !overview.isLoading,(try? await home.evaluateJavaScript("typeof window.applyIEEEAuthors")) as? String=="function" {break}
            try await Task.sleep(nanoseconds:100_000_000)
        }
        let payload=#"{"rows":[{"board":"id-7","number":"MM-1","publication":"IEEE TMM","title":"Test","status":"Submitted","source":"IEEE"}]}"#
        _=try await home.callAsyncJavaScript("save([],'leeamy');window.receivePapers(payload)",arguments:["payload":payload],in:nil,contentWorld:.page)
        // A failed author page should not keep the whole refresh busy for 12 seconds.
        overview.offline=true
        let start=Date()
        let unavailable=await IEEEOverviewReader().read(web:overview,home:home,payload:payload,assets:assets)
        precondition(unavailable==0 && overview.failures==1 && Date().timeIntervalSince(start)<4)
        overview.offline=false
        print("PASS offline IEEE author lookup stops promptly and allows retry")
        let n=await IEEEOverviewReader().read(web:overview,home:home,payload:payload,assets:assets)
        guard n==1 else {
            let remaining=try await home.callAsyncJavaScript("return window.missingIEEEAuthors(payload).length",arguments:["payload":payload],in:nil,contentWorld:.page)
            let data=try? await overview.evaluateJavaScript(String(contentsOf:assets.appendingPathComponent("ieee-overview.js"),encoding:.utf8))
            print("fixture diagnostics",remaining as Any,overview.url?.path ?? "nil",data as Any)
            throw SubmissionReadError("Missing synthetic byline")
        }
        let preserved=try await home.callAsyncJavaScript("""
           if(records[0].date!=='2026-12-02'||Deck.describe(records,author)[0].authorRoles.join(',')!=='第二作者,通讯作者,尾作者')return false;
           save([{...records[0],correspondenceOverride:false}]);
           window.receivePapers(payload);
           return !window.missingIEEEAuthors(payload).length && Deck.describe(records,author)[0].authorRoles.join(',')==='第二作者,尾作者';
           """,arguments:["payload":payload],in:nil,contentWorld:.page)
        if preserved as? Bool != true {
            print("synthetic author result",try await home.evaluateJavaScript("JSON.stringify(Deck.describe(records,author))") as Any)
            throw SubmissionReadError("role or date not saved")
        }
        print("PASS IEEE overview links, author order, corresponding, submission date, manual override and cache")
        let web=TestWeb(frame:bounds,configuration:config)
        show(web)
        let suite="PaperDeck.Tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        let tmp=temp.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:tmp)}
        let test=AccountSecret(account:"demo",password:"demo-pass")
        let vault=try AccountVault.create("test-only",at:tmp)
        _=try vault.saving(.init(review:test,ieee:test))
        precondition((try? AccountVault.unlock("incorrect",at:tmp))==nil)
        let (_,accounts)=try AccountVault.unlock("test-only",at:tmp)
        precondition(accounts.review==test && accounts.ieee==test)
        print("PASS vault save, denial and unlock")
        web.provider = .bmj
        for history in [true,false] {
            let track=PortalRun(.bmj,assets:assets,defaults:defaults)
            web.mode=history ? "bmj-history":"bmj-id"
            if !history { track.bmjPlan=["bmj-2025-123456","bmjopen-2025-654321"] }
            let result=try await track.run(in:web,account:nil)
            let count=try Shared.validate(Data(result.utf8),source:"BMJ")
            precondition(!track.attempted && count==(history ? 1:2))
            print("PASS BMJ",web.mode,"WebKit refresh without stored credentials")
        }
        for source in [Portal.taylor,.wiley,.frontiers,.openReview,.ieee,.springer] {
            web.provider=source
            for mode in (source == .springer || source.usesAuthorDashboard) ? (source.usesAuthorDashboard ? ["orcid"] : [])+["login","reuse","verify","limit"] : (source == .ieee ? ["signup"] : [])+["login","reuse","prompt","verify","denied","limit"] {
                defaults.set(mode=="prompt",forKey:CookieChoice.key)
                print("START",source,mode)
                let run=PortalRun(source,assets:assets,defaults:defaults)
                web.mode=mode
                var sawChallenge=false, sawDenial=false
                if mode=="orcid" {
                    run.presentPage={message,host in
                        if message.contains("ORCID") && host=="orcid.org" {sawChallenge=true}
                    }
                }
                if mode=="denied" {
                    let showError:(String,String)->Void={message,_ in
                        if message.contains("密码"){sawDenial=true}
                    }
                    if source == .ieee {run.presentPage=showError}
                    else {run.presentLoginFailure=showError}
                }
                if mode=="prompt" {
                    defaults.set(true,forKey:"paused."+source.rawValue)
                    run.presentPage={message,_ in
                        if message.contains("完成验证"){sawChallenge=true}
                    }
                }
                let login=(source == .springer || source.usesAuthorDashboard) ? AccountSecret(account:"demo@example.invalid",password:"demo-pass") : mode=="denied" ? AccountSecret(account:"demo",password:"wrong") : test
                let drive=Task { @MainActor in
                    var firstVisit:Int?
                    for cycle in 0..<130 {
                        try await Task.sleep(nanoseconds:120_000_000)
                        if web.mode=="orcid", sawChallenge, !web.isLoading {
                            let untouched=try await web.evaluateJavaScript("[...document.querySelectorAll('input:not([type=hidden])')].every(e=>!e.value)") as? Bool
                            precondition(!run.attempted && untouched==true)
                            web.mode="reuse"
                            _=web.load(URLRequest(url:URL(string:"https://example.invalid")!))
                        }
                        if sawDenial && cycle>=25 {
                            let kept=try await web.evaluateJavaScript("window.attempts===1 && document.querySelector('[role=alert]')?.innerText==='Invalid credentials'") as? Bool
                            precondition(kept==true && run.showingPage && defaults.bool(forKey:"denied."+source.rawValue))
                            run.dismiss()
                            return
                        }
                        if cycle==35 {
                            let debug=try? await web.evaluateJavaScript("[location.origin,location.pathname,document.hidden,document.cookie.length,document.body.innerText.slice(0,60)]")
                            print("fixture",debug ?? "nil")
                        }
                        if web.mode=="signup" {
                            // Website startup is asynchronous, especially during a cold
                            // simulator boot. Wait for the click, then observe another
                            // probe interval before handing the fixture off to sign-in.
                            let visits=try await web.evaluateJavaScript("window.visits ?? 0") as? Int
                            guard !run.attempted, let visits, (0...1).contains(visits) else {
                                print("FAIL registration click count or premature form submission",visits as Any,run.attempted)
                                exit(1)
                            }
                            if visits==0 && firstVisit==nil {continue}
                            guard visits==1 else {print("FAIL lost registration click");exit(1)}
                            if firstVisit==nil {firstVisit=cycle}
                            guard let firstVisit,cycle-firstVisit>=8 else {continue}
                            web.mode="login"
                            _=web.load(URLRequest(url:URL(string:"https://example.invalid")!))
                        }
                        if web.mode=="prompt" && run.attempted && !sawChallenge,
                           let title=try? await web.evaluateJavaScript("document.body.innerText") as? String,title=="signed in" {
                            let ok=try await web.evaluateJavaScript("window.cookieAccepted && !window.bad && window.attempts===1") as? Bool
                            precondition(ok==true)
                            _=try await web.evaluateJavaScript("document.body.innerText='Verification code'")
                        }
                        if web.mode=="prompt" && sawChallenge {
                            precondition(web.loaded.last?.contains(source == .ieee ? "SSO.saml2":"/login")==true)
                            web.mode="reuse"
                            _=web.load(URLRequest(url:URL(string:"https://example.invalid")!))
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
                    let raw=try await run.run(in:web,account:login,interactive:mode=="orcid" || mode=="prompt" || (mode=="denied" && source == .ieee),visible:mode=="orcid")
                    if mode=="prompt" {precondition(sawChallenge && !defaults.bool(forKey:"paused."+source.rawValue))}
                    guard ["signup","login","reuse","prompt","orcid"].contains(mode),run.attempted==(!["reuse","orcid"].contains(mode)),raw.contains("Example ") else {exit(2)}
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
                    if mode=="denied" {precondition(sawDenial)}
                    defaults.removeObject(forKey:"paused."+source.rawValue)
                }
                print("PASS",source.rawValue,mode)
            }
        }
        let (_, existing)=try AccountVault.unlock("test-only",at:tmp)
        var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(existing)) as! [String:Any]
        legacy["trackers"]=[UUID().uuidString]
        let migrated=try JSONDecoder().decode(AccountVault.Accounts.self,from:JSONSerialization.data(withJSONObject:legacy))
        let clean=try JSONSerialization.jsonObject(with:JSONEncoder().encode(migrated)) as! [String:Any]
        precondition(migrated==existing && clean["trackers"]==nil)
        precondition(ElsevierLinks.destination("https://track.authorhub.elsevier.com/?uuid="+UUID().uuidString)==nil)
        print("PASS retired Elsevier URL rejected, account vault migration preserves other accounts")
    }
}

@MainActor
final class OverviewFixture:WKWebView {
    var offline=false,failures=0
    override func load(_ request:URLRequest)->WKNavigation? {
        precondition(request.url?.absoluteString=="https://ieee.submission.researchexchange.com/submission/submissionBoard/id-7/finalReview")
        if offline {
            failures+=1
            navigationDelegate?.webView?(self,didFailProvisionalNavigation:nil,withError:URLError(.notConnectedToInternet))
            return nil
        }
        return loadHTMLString("""
        <h1>Submission Overview</h1><div>Submitted On: 2026-12-02</div><h2>Authors</h2>
        <table><tr><td>1</td><td>Bo Yu</td><td>-</td><td>-</td></tr>
        <tr><td>2</td><td>Amy Lee<br>Corresponding Author</td><td>-</td><td>-</td></tr></table>
        """,baseURL:request.url)
    }
}
