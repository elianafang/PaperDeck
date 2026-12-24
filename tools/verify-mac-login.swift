import Foundation
import Security
import WebKit

enum IEEEStore { static let dashboard=URL(string:"https://example.invalid/")! }

@main struct VerifyMacLogin {
    @MainActor static func main() throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        guard root.path.hasPrefix("/private/tmp/paperdeck-login.") else {exit(2)}
        let path=root.appendingPathComponent("fixture")
        let a=AccountSecret(account:"placeholder-one",password:"secret-one")
        let b=AccountSecret(account:"placeholder-two",password:"secret-two")
        let pair=AccountVault.Accounts(review:a,ieee:b)
        let auto=MacAutoLogin.file(path)
        guard MacAutoLogin.unlocked else {print("Mac is locked");exit(3)}
        switch CommandLine.arguments.last {
        case "--create":
            let v=try AccountVault.create("mock-123",at:path).saving(pair)
            try MacAutoLogin.replace(.init(review:nil,ieee:b),vault:v,at:path)
            let bytes=try Data(contentsOf:auto)
            for s in [a.account,b.account,b.password,"mock-123"] {precondition(bytes.range(of:Data(s.utf8))==nil)}
            print("PASS local test key and encrypted login file")
        case "--browser":
            guard AccountVault.location.path == path.path else {exit(2)}
            let app=NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                do {try await checkBrowser();exit(0)}
                catch {print("FAIL isolated WebKit sign-in",error.localizedDescription);exit(4)}
            }
            DispatchQueue.global().asyncAfter(deadline:.now()+35){exit(5)}
            app.run()
        case "--restart":
            precondition((try? MacAutoLogin.read(.ieee,at:path))==b)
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
                let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.paperdeck.mac.autologin.v1",kSecAttrAccount as String:id]
                precondition(SecItemCopyMatching(q as CFDictionary,nil)==errSecItemNotFound)
            }
            print("PASS login item removed")
        default: exit(2)
        }
    }

    // The form is local HTML in an ephemeral WebView. CSP forbids network
    // access, navigation via form submission and external resources.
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
