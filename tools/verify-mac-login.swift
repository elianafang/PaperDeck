import Foundation
import Security
import WebKit

enum IEEEStore { static let dashboard=URL(string:"https://example.invalid/")! }

@main struct VerifyMacLogin {
    @MainActor static func main() {
        do { try run() } catch {print("FAIL isolated login test",error.localizedDescription);exit(1)}
    }
    @MainActor static func run() throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        guard root.path.hasPrefix("/private/tmp/paperdeck-login.") else {exit(2)}
        let path=root.appendingPathComponent("fixture")
        let a=AccountSecret(account:"placeholder-one",password:"secret-one")
        let b=AccountSecret(account:"placeholder-two",password:"secret-two")
        let sn=AccountSecret(account:"reader@example.invalid",password:"fixture-three")
        let tf=AccountSecret(account:"tf@example.invalid",password:"test-taylor-secret")
        let wi=AccountSecret(account:"wi@example.invalid",password:"test-wiley-secret")
        let cm=AccountSecret(account:"cm@example.invalid",password:"test-cmt-secret")
        let fr=AccountSecret(account:"frontiers@example.invalid",password:"test-frontiers-secret")
        let pair=AccountVault.Accounts(review:a,ieee:b,springer:sn,taylor:tf,wiley:wi,cmt:cm,frontiers:fr)
        let auto=MacAutoLogin.file(path)
        if CommandLine.arguments.last=="--publishers" {
            let app=NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                do { try await checkPublishers(); exit(0) }
                catch { print("FAIL publisher WebKit test",error.localizedDescription); exit(4) }
            }
            DispatchQueue.global().asyncAfter(deadline:.now()+35){exit(5)}
            app.run()
            return
        }
        if CommandLine.arguments.last=="--springer-session" {
            let app=NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                do {try await checkSpringer(session:sn);exit(0)}
                catch {print("FAIL isolated WebKit sign-in",error.localizedDescription);exit(4)}
            }
            DispatchQueue.global().asyncAfter(deadline:.now()+35){exit(5)}
            app.run()
            return
        }
        guard MacAutoLogin.unlocked else {print("Mac is locked");exit(3)}
        switch CommandLine.arguments.last {
        case "--create":
            let v=try AccountVault.create("mock-123",at:path).saving(pair)
            try MacAutoLogin.replace(.init(review:nil,ieee:b,springer:sn,taylor:tf,wiley:wi,cmt:cm,frontiers:fr),vault:v,at:path)
            let bytes=try Data(contentsOf:auto)
            for s in [a.account,b.account,b.password,sn.account,sn.password,tf.account,tf.password,wi.account,wi.password,cm.account,cm.password,fr.account,fr.password,"mock-123"] {precondition(bytes.range(of:Data(s.utf8))==nil)}
            print("PASS local test key and encrypted login file")
        case "--browser":
            guard AccountVault.location.path == path.path else {exit(2)}
            let app=NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                do {try await checkBrowser();try await checkSpringer();try await checkPublishers(stored:[.taylor:tf,.wiley:wi,.frontiers:fr]);exit(0)}
                catch {print("FAIL isolated WebKit sign-in",error.localizedDescription);exit(4)}
            }
            DispatchQueue.global().asyncAfter(deadline:.now()+35){exit(5)}
            app.run()
        case "--reject-unrelated":
            #if PAPERDECK_DEVICE_SERVICE
            let data=try JSONSerialization.jsonObject(with:Data(contentsOf:auto)) as! [String:Any]
            guard let id=UUID(uuidString:data["id"] as! String),KeyClient.request("read",id:id)==nil else {exit(10)}
            print("PASS unrelated client denied access to test item")
            #else
            exit(2)
            #endif
        case "--upgrade-read":
            guard try MacAutoLogin.read(.ieee,at:path)==b,
                  try MacAutoLogin.read(.springer,at:path)==sn, try MacAutoLogin.read(.taylor,at:path)==tf, try MacAutoLogin.read(.wiley,at:path)==wi, try MacAutoLogin.read(.cmt,at:path)==cm, try MacAutoLogin.read(.frontiers,at:path)==fr,
                  (try? MacAutoLogin.read(.openReview,at:path))==nil else { exit(6) }
            print("PASS upgraded process read opted-in fixture credentials without re-saving")
        case "--repair-test":
            let original = try Data(contentsOf:path)
            let selected:Set<Portal> = [.ieee,.springer,.taylor,.wiley,.cmt,.frontiers]
            let prior=try Data(contentsOf:auto)
            guard (try? MacAutoLogin.restore(password:"wrong-fixture",enabled:selected,at:path)) == nil,
                  try Data(contentsOf:auto)==prior else {exit(8)}
            try MacAutoLogin.replace(.init(),vault:nil,at:path)
            var legacy=try JSONSerialization.jsonObject(with:prior) as! [String:Any]
            legacy.removeValue(forKey:"service")
            try JSONSerialization.data(withJSONObject:legacy).write(to:auto)
            try MacAutoLogin.restore(password:"mock-123",enabled:selected,at:path)
            guard try MacAutoLogin.read(.ieee,at:path)==b, try MacAutoLogin.read(.springer,at:path)==sn, try MacAutoLogin.read(.taylor,at:path)==tf, try MacAutoLogin.read(.wiley,at:path)==wi, try MacAutoLogin.read(.cmt,at:path)==cm, try MacAutoLogin.read(.frontiers,at:path)==fr,
                  (try? MacAutoLogin.read(.openReview,at:path))==nil, try Data(contentsOf:path)==original
            else {exit(9)}
            print("PASS legacy migration, original vault unchanged, opted-out account skipped and wrong password rejected")
        case "--restart":
            precondition((try? MacAutoLogin.read(.ieee,at:path))==b)
            precondition((try? MacAutoLogin.read(.springer,at:path))==sn)
            precondition((try? MacAutoLogin.read(.taylor,at:path))==tf)
            precondition((try? MacAutoLogin.read(.wiley,at:path))==wi)
            precondition((try? MacAutoLogin.read(.cmt,at:path))==cm)
            precondition((try? MacAutoLogin.read(.frontiers,at:path))==fr)
            precondition((try? MacAutoLogin.read(.openReview,at:path))==nil)
            let v=try AccountVault.unlock("mock-123",at:path).0
            let next=try AccountVault.create("mock-456",at:path,replacing:v).saving(pair)
            precondition((try? MacAutoLogin.read(.ieee,at:path))==nil)
            try MacAutoLogin.replace(pair,vault:next,at:path)
            precondition((try? MacAutoLogin.read(.openReview,at:path))==a)
            let good=try Data(contentsOf:auto)
            var bad=try JSONSerialization.jsonObject(with:good) as! [String:Any]
            bad["box"]=Data(repeating:1,count:48).base64EncodedString()
            try JSONSerialization.data(withJSONObject:bad).write(to:auto)
            precondition((try? MacAutoLogin.read(.ieee,at:path))==nil)
            try good.write(to:auto)
            print("PASS fresh process, selective enrollment, password rotation and stale/tampered record rejection")
        case "--remove":
            let id=(try? JSONSerialization.jsonObject(with:Data(contentsOf:auto)) as? [String:Any])?["id"] as? String
            try MacAutoLogin.replace(.init(),vault:nil,at:path)
            precondition(!FileManager.default.fileExists(atPath:auto.path))
            if let id {
                #if PAPERDECK_DEVICE_SERVICE
                guard let uuid=UUID(uuidString:id), KeyClient.request("read",id:uuid)==nil else {exit(9)}
                #else
                let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.paperdeck.mac.autologin.v1",kSecAttrAccount as String:id]
                precondition(SecItemCopyMatching(q as CFDictionary,nil)==errSecItemNotFound)
                #endif
            }
            print("PASS login item removed")
        default: exit(2)
        }
    }

    // The form is local HTML in an ephemeral WebView. CSP forbids network
    // access, navigation via form submission and external resources.
    @MainActor static func checkPublishers(stored:[Portal:AccountSecret]=[:]) async throws {
        let suite="PaperDeck.test."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        var code=try String(contentsOfFile:"source/PublisherPortal.js",encoding:.utf8)
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view=WKWebView(frame:NSRect(x:0,y:0,width:920,height:700),configuration:config)
        func load(_ html:String,_ url:URL,_ context:[String:Any]=[:]) async throws -> String {
            view.loadHTMLString("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'\"><main>"+html+"</main>",baseURL:url)
            for _ in 0..<80 {
                try await Task.sleep(nanoseconds:100_000_000)
                if !view.isLoading && view.url?.host==url.host {
                    return try await view.callAsyncJavaScript("return "+code,arguments:context,in:nil,contentWorld:.defaultClient) as? String ?? "invalid"
                }
            }
            throw SubmissionReadError("offline timeout")
        }
        for portal in [Portal.taylor,.wiley,.frontiers] {
            let home=portal.authorDashboard!
            let login=PortalLogin(portal,defaults:defaults)
            let provider=URL(string:portal == .frontiers ? "https://www.frontiersin.org/people/login" : portal == .taylor ? "https://accounts.taylorfrancis.com/identity/#/login" : "https://wiley.scienceconnect.io/login")!
            precondition(!login.enabled && portal.permits(provider) && portal.passwordPage(provider))
            let secret=stored[portal] ?? AccountSecret(account:"user@example.invalid",password:"fixture-password")
            if stored[portal] != nil {
                login.enable()
                precondition(login.sessionAccount == nil)
            } else { login.apply(secret,automatic:true) }
            login.begin()
            let formTF=#"<form><input name="inputEmail" id="inputEmail"><input type="password" name="password"><button id="loginBtn" type="submit">LOGIN</button></form>"#
            let formWI=##"<form action="#"><input type="hidden" name="email" value="\##(secret.account)"><input type="password" name="password"><button type="submit">Sign in</button></form>"##
            let formFR=#"<form><input name="emailAddress"><input type="password" name="password"><button id="button-login" type="submit">Log in with email</button><button type="submit">Continue with ORCID</button></form>"#
            let route = portal == .frontiers ? [] : portal == .wiley ? ["https://wiley.scienceconnect.io/api/oauth/2/orcid/start",
                "https://scienceconnect.io/proxy/api/oauth/2/orcid/start","https://scienceconnect.io/api/oauth/2/orcid/start",
                "https://scienceconnect.io/proxy/api/oauth/2/orcid/callback?code=mock"] :
                ["https://api.taylorfrancis.com/v2/auth/user/auth/orcid","https://api.taylorfrancis.com/v2/auth/user/auth/orcid/callback?code=mock"]
            for link in route + ["https://orcid.org/oauth/authorize","https://orcid.org/signin"] {
                let url=URL(string:link)!
                precondition(portal.isORCIDRoute(url) && !portal.passwordPage(url) && !Portal.springer.isORCIDRoute(url))
            }
            for link in ["https://orcid.org.evil.invalid/signin","http://orcid.org/signin",
                "https://id@orcid.org/signin","https://orcid.org:8080/signin","https://scienceconnect.io/other",
                "https://api.taylorfrancis.com/v2/auth/user/auth/orcid/fake"] {
                let url=URL(string:link)!
                precondition(!portal.isORCIDRoute(url) && !portal.permits(url))
            }
            let orcidURL=URL(string:"https://orcid.org/signin")!
            let fake=try await load(portal == .taylor ? formTF : formWI,orcidURL)
            try await login.advance(view)
            let untouched=try await view.evaluateJavaScript("document.querySelector('input[type=password]').value === ''") as? Bool
            guard fake.isEmpty, untouched==true, !login.attempted else {throw SubmissionReadError("ORCID boundary")}
            print("PASS",portal.rawValue,"interactive ORCID redirects, no password injection or list capture")
            func page(_ html:String) async throws {
                _=try await load(html,provider)
                if portal == .taylor { _=try await view.evaluateJavaScript("location.hash='#/login'") }
                _=try await view.evaluateJavaScript("window.clicks=0;document.addEventListener('submit',e=>{e.preventDefault();window.clicks++}); true")
            }
            if portal == .wiley {
                try await page(##"<iframe hidden></iframe><form action="#"><input name="email" id="email-input"><button id="sign-in-btn" type="submit">继续</button></form>"##)
                try await login.advance(view)
                try await login.advance(view)
                let ok=try await view.callAsyncJavaScript("return window.clicks===1 && document.querySelector('input').value===expected",arguments:["expected":secret.account],in:nil,contentWorld:.page) as? Bool
                guard ok==true,!login.attempted else {throw SubmissionReadError("CONNECT identity step")}
            }
            try await page(portal == .frontiers ? formFR : portal == .taylor ? formTF:formWI)
            try await login.advance(view)
            try await login.advance(view)
            let ok=try await view.callAsyncJavaScript("return window.clicks===1 && document.querySelector('input').value===expected && document.querySelector('input[type=password]').value===password",arguments:["expected":secret.account,"password":secret.password],in:nil,contentWorld:.page) as? Bool
            guard ok==true,login.attempted else {throw SubmissionReadError(portal.rawValue+" did not submit once")}
            login.signedIn()
            login.begin()
            try await page("<p>Verification code</p>"+(portal == .frontiers ? formFR : portal == .taylor ? formTF:formWI))
            do {try await login.advance(view)} catch {}
            guard login.paused,!login.attempted else {throw SubmissionReadError("challenge was ignored")}
            login.apply(nil,automatic:false)
            print("PASS",portal.rawValue,stored[portal] == nil ? "session" : "isolated Keychain", "automatic submit once, pause on challenge")
            let body=portal == .frontiers
                ? "<h1>My Submissions</h1><article data-manuscript-id='P-7'><h3>A study</h3><p>Interactive Review</p><p>Journal: Example</p></article><article><h3>Draft title</h3><p>In Preparation</p><p>Journal: Example</p></article>"
                : portal == .taylor
                ? "<table><tr><th>Title</th><th>Submission ID</th><th>Journal</th><th>Status</th></tr><tr><td>A study</td><td>P-7</td><td>Example</td><td>With Editor</td></tr></table>"
                : "<article><h3>A study</h3><p>In Screening</p><p>Journal: Example</p><p>Manuscript ID: P-7</p></article>"
            let refusal=try await load(body,provider)
            precondition(refusal.isEmpty)
            let json=try await load(body,home)
            let rows=try JSONSerialization.jsonObject(with:Data(json.utf8)) as? [[String:String]]
            guard rows?.count==1,rows?.first?["number"]=="P-7",rows?.first?["title"]=="A study",
                  rows?.first?["publication"]=="Example" else { throw SubmissionReadError("Invalid dashboard row") }
            login.signedIn()
            precondition(login.dashboardConnected && !login.canSignIn && !login.attempted)
            let restored=PortalLogin(portal,defaults:defaults)
            precondition(restored.dashboardConnected && !restored.canSignIn)
            let partial=try await load(body+"<button aria-label='Next page'>Next</button>",home)
            precondition(partial=="incomplete")
            print("PASS offline WebKit",portal.rawValue,"list, login boundary, restart, incomplete page")
        }
        let journal=URL(string:"https://mc.manuscriptcentral.com/heart")!
        let fixture="""
        <h1>Author Dashboard</h1><h2>Submitted Manuscripts</h2>
        <table><tr><th>Status</th><th>ID</th><th>Title</th><th>Submitted</th><th>Reviews Completed</th><th>Last Updated</th></tr>
        <tr><td>ADM: Example<br>Under Review</td><td>H-2026-001.R2</td><td>Example study</td><td>1-Feb-2026</td><td>0</td><td>2 Mar 2026</td></tr></table>
        """
        let authorRows=try await load(fixture,journal,["scholarOneSite":"heart"])
        let wrongJournal=try await load(fixture,journal,["scholarOneSite":"gut"])
        let reviewer=try await load(fixture.replacingOccurrences(of:"Author Dashboard",with:"Reviewer Center"),journal,["scholarOneSite":"heart"])
        guard authorRows.contains("Under Review"),authorRows.contains("2026-03-02"),authorRows.contains(#""revision":"R2""#),
              authorRows.contains(#""reviewsCompleted":"0""#),!authorRows.contains("ADM:"),wrongJournal=="wrong-site",reviewer=="wrong-role"
        else {throw SubmissionReadError("ScholarOne boundary or fields: "+authorRows)}
        print("PASS offline WebKit ScholarOne author list, revision, counts, role and journal")
        let bmj=Portal.bmj
        let paper=Portal.bmjArticle("bmj-2025-123456")!
        precondition(!Portal.managed.contains(bmj) && Portal.tracked.contains(bmj))
        precondition(bmj.isDashboard(paper) && !bmj.passwordPage(paper) && !bmj.isDashboard(Portal.bmjHome))
        precondition(Portal.bmjArticle("../login")==nil && !bmj.permits(URL(string:"https://whereismypaper.bmj.com.example.invalid/")!))
        precondition(bmj.isORCIDRoute(URL(string:"https://orcid.org/signin")!))
        let item=#"<h1 id="msId">bmj-2025-123456</h1><div class="manuscriptDetailsContainer"><div><span class="detailLabel">Status:</span><span class="detailValue">Under review</span></div><div><span class="detailLabel">Submission date:</span><span class="detailValue">12 Jun 2026</span></div></div>"#
        let guest=try await load(item,paper)
        let mismatch=try await load(item,Portal.bmjArticle("bmj-2025-654321")!)
        let landing=try await load(item,Portal.bmjHome)
        guard guest.contains("Under review"),guest.contains("submittedAt"),mismatch=="incomplete",landing.isEmpty else {
            throw SubmissionReadError("BMJ article boundary")
        }
        print("PASS offline WebKit BMJ anonymous status, submission date, ID guard and ORCID boundary")
        code=try String(contentsOfFile:"source/ElsevierPortal.js",encoding:.utf8)
        let cn="https://webapps.elsevier.cn/st-wechat/"
        let detail="""
        <div data-cy="details-manuscript-title">Offline title</div>
        <div data-cy="details-manuscript-status"><b>当前进度：</b><span>With Editor</span></div>
        <div data-cy="details-manuscriptnumber"><span>Manuscript Number</span><div>P-7</div></div>
        <div data-cy="details-journalname">期刊<div>Example</div></div><input value="do-not-read">
        """
        let form=try await load(detail,URL(string:cn+"manuscript-query")!)
        precondition(!form.contains("Offline title") && form.contains("error"))
        let checked=try await load(detail,URL(string:cn+"manuscript-status?id=demo")!)
        precondition(checked.contains("P-7") && checked.contains("With Editor") && !checked.contains("do-not-read"))
        let em="""
        <h2>Submissions Being Processed</h2><table>
        <tr><th>Title</th><th>Manuscript Number</th><th>Current Status</th></tr>
        <tr><td>Offline title</td><td>P-7</td><td>With Editor</td></tr></table>
        """
        let list=try await load(em,URL(string:"https://www.editorialmanager.com/test/")!)
        precondition(list.contains("P-7") && list.contains("With Editor"))
        let wrong=try await load(em,URL(string:"https://example.invalid/")!)
        precondition(wrong.isEmpty)
        print("PASS offline WebKit Elsevier China form, verified result, Editorial Manager list and foreign origin")
    }

    @MainActor static func checkSpringer(session:AccountSecret?=nil) async throws {
        let suite="PaperDeck.test."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let login=PortalLogin(.springer,defaults:defaults)
        let dashboard=URL(string:"https://link.springernature.com/home/")!
        guard login.springerFallback(for:URL(string:"https://idp.springernature.com/auth/personal")) == nil,
              login.springerFallback(for:dashboard)?.absoluteString == "https://my-profile.springernature.com/",
              login.springerFallback(for:dashboard) == nil else { throw SubmissionReadError("Unexpected 503 retry") }
        if let session {login.restoreSession(session)}
        login.enable()
        login.begin()
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let web=WKWebView(frame:NSRect(x:0,y:0,width:920,height:700),configuration:config)
        let policy="<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; form-action 'none'; script-src 'unsafe-inline'\">"
        func load(_ html:String, _ url:String) async throws {
            web.loadHTMLString(policy+html,baseURL:URL(string:url))
            for _ in 0..<80 {
                try await Task.sleep(nanoseconds:100_000_000)
                if !web.isLoading && web.url?.host==URL(string:url)?.host {return}
            }
            throw SubmissionReadError("Offline fixture timeout")
        }
        let form="""
        <form action="/login" method="post"><input type="email"><input type="password"><button>Log in</button></form>
        <script>window.clicks=0;document.forms[0].onsubmit=e=>{
          e.preventDefault(); const f=e.target.elements;
          if(f[0].value==='reader@example.invalid' && f[1].value==='fixture-three')window.clicks++;
        }</script>
        """
        try await load(form,"https://idp.springernature.com/auth/personal/springernature")
        try await login.advance(web)
        try await login.advance(web)
        let clicks=try await web.evaluateJavaScript("window.clicks") as? Int
        guard clicks==1,login.attempted,login.springerFallback(for:dashboard)==nil else {throw SubmissionReadError("Springer did not submit once")}
        guard !login.paused else {throw SubmissionReadError("503 blocked next login")}
        login.pause()
        guard login.springerFallback(for:dashboard)==nil, login.paused else { throw SubmissionReadError("Existing pause cleared") }
        try await load("""
        <main><h2>Your research</h2><button role="tab" aria-selected="true" aria-controls="list">Submitted (1)</button>
        <section id="list"><article><h3>Offline manuscript</h3><p>Journal: Sample Journal</p>
        <p>Manuscript ID: SN-45</p><p>Status: Peer review</p></article></section></main>
        ""","https://link.springernature.com/home/")
        let script=try String(contentsOfFile:"source/SpringerPortal.js",encoding:.utf8)
        let result=try await web.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
        guard let json=result,let rows=try JSONSerialization.jsonObject(with:Data(json.utf8)) as? [[String:String]], rows.count==1,
              rows.first?["number"]=="SN-45",rows.first?["publication"]=="Sample Journal",rows.first?["status"]=="Peer review"
        else {throw SubmissionReadError("Springer dashboard extraction failed")}
        login.signedIn()
        print("PASS offline Springer WebKit, isolated credential, single login and Submitted list")
    }

    @MainActor static func checkBrowser() async throws {
        let suite="PaperDeck.test."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let login=PortalLogin(.ieee,defaults:defaults)
        login.enable()
        login.begin()
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let web=WKWebView(frame:NSRect(x:0,y:0,width:920,height:700),configuration:config)
        let form="""
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; form-action 'none'; script-src 'unsafe-inline'">
        <form action="/login" method="post"><input name="pf.username"><input name="pf.pass" type="password">
        <input type="submit" value="Sign in"></form>
        <script>
        window.clicks=0;
        document.forms[0].onsubmit=e=>{
          e.preventDefault();window.clicks++;
          if(e.target.elements['pf.username'].value==='placeholder-two' && e.target.elements['pf.pass'].value==='secret-two')
            document.body.innerHTML='<h1>My Submissions</h1>'+['Publication','Submission Status','Author Role'].map((t,i)=>
              '<div><label for="s'+i+'">'+t+'</label><select id="s'+i+'"><option>Restricted</option><option>All '+['Publications','Submission Statuses','Author Roles'][i]+'</option></select></div>').join('')+
              '<ul><li>IEEE TMM<h2>Local fixture</h2><div>Manuscript ID: 001</div><div>Submission Status: Submitted</div></li></ul>'
        }
        </script>
        """
        web.loadHTMLString(form,baseURL:URL(string:"https://services10.ieee.org/idp/SSO.saml2"))
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds:150_000_000)
            if !web.isLoading && web.url != nil {break}
        }
        guard let url=web.url, Portal.ieee.passwordPage(url),login.canSignIn else {throw SubmissionReadError("Form is not ready")}
        try await login.advance(web)
        try await login.advance(web)
        let clicks=try await web.evaluateJavaScript("window.clicks") as? Int
        guard clicks==1,login.attempted else {throw SubmissionReadError("Expected one form submission")}
        let script=try String(contentsOfFile:"source/IEEEPortal.js",encoding:.utf8)
        for _ in 0..<28 {
            let result=try await web.callAsyncJavaScript("return "+script,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
            if result?.contains("Local fixture")==true {
                let all=try await web.evaluateJavaScript("Array.from(document.querySelectorAll('select')).filter(s=>s.selectedIndex===1).length") as? Int
                guard all==3 else {throw SubmissionReadError("Incomplete filter selection")}
                login.signedIn()
                print("PASS offline WebKit: silent Keychain sign-in, single click, all three filters, parsed IEEE list")
                return
            }
            try await Task.sleep(nanoseconds:350_000_000)
        }
        throw SubmissionReadError("No fixture rows")
    }
}
