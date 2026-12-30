
// A local, script-restricted replacement for the first redirect to a sign-in
// page. The only form handler records a count; nothing is sent to a site.
@MainActor
final class OfflinePortalWebView: WKWebView {
    enum Page { case form, challenge, denied, author }
    var page = Page.form
    var requests = 0
    var portal = Portal.cmt
    override func load(_ request: URLRequest) -> WKNavigation? {
        requests += 1
        let address: String
        let html: String
        if page == .author {
            address = "https://cmt3.research.microsoft.com/A2027/Submission/Index"
            html = """
            <h3>Author Console</h3><table><thead><tr><th>Submission ID</th><th>Paper Title</th><th>Status</th></tr></thead><tbody>
            <tr><td>7</td><td>Mercury</td><td>Under Review</td></tr></tbody></table>
            """
        } else {
            switch portal {
            case .cmt: address = "https://cmt3.research.microsoft.com/User/Login?ReturnUrl=%2F"
            case .openReview: address = "https://openreview.net/login"
            case .springer: address = "https://idp.springernature.com/auth/personal"
            case .taylor: address = "https://accounts.taylorfrancis.com/identity#/login"
            case .wiley: address = "https://wiley.scienceconnect.io/login"
            case .ieee: preconditionFailure("Use OfflineIEEE")
            case .frontiers, .bmj, .scholarOne: preconditionFailure("Use dedicated publisher fixtures")
            }
            html = """
            <p>\(page == .challenge ? "Verification code" : page == .denied ? "Incorrect password" : "Sign in")</p>
            <form id="loginForm" method="post"><input id="emailTextbox"><input type="password" id="passwordTextbox">
            <button type="submit">Log In</button></form>
            <script>window.submits=0; document.forms[0].onsubmit=e=>{e.preventDefault();window.submits++}</script>
            """
        }
        return loadHTMLString("""
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; form-action 'none'; script-src 'unsafe-inline'">
            \(html)
            """,baseURL:URL(string:address)!)
    }
}

@MainActor
final class OfflineSignIn {
    let key = "fixture.background." + UUID().uuidString
    let defaults: UserDefaults
    let secret = AccountSecret(account:"demo@example.invalid",password:"fixture-only")
    let web: OfflinePortalWebView
    var cache: URL { URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(key+".json") }
    init(_ portal:Portal) {
        defaults = UserDefaults(suiteName:key)!
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        web = OfflinePortalWebView(frame:NSRect(x:0,y:0,width:1010,height:730),configuration:config)
        web.portal = portal
    }
    func cleanUp() { defaults.removePersistentDomain(forName:key) }
    func wait(_ login:PortalLogin, whileRefreshing:()->Bool, simulateSuccess:Bool=false) async throws {
        var submitted = false
        for _ in 0..<150 {
            try await Task.sleep(for:.milliseconds(80))
            guard !login.visible else { throw SubmissionReadError("Unexpected window for " + login.portal.rawValue) }
            if !whileRefreshing() {
                guard submitted == simulateSuccess else {throw SubmissionReadError("Unexpected login count")}
                return
            }
            if simulateSuccess, !submitted, login.attempted,
               let count = try? await web.evaluateJavaScript("window.submits") as? Int, count == 1 {
                guard login.canSignIn else { throw SubmissionReadError("Premature pause during submission") }
                submitted = true
                web.page = .author
                _ = web.load(URLRequest(url:CMTConsole.home))
            }
        }
        throw SubmissionReadError("Timeout for " + login.portal.rawValue)
    }
    func checkHandoff(_ login:PortalLogin, open:()->Void, refreshing:()->Bool) async throws {
        let before = web.requests
        guard login.paused, login.needsAttention, !login.attempted else {
            throw SubmissionReadError("Missing pause on challenge for "+login.portal.rawValue)
        }
        defer {login.hide()}
        open()
        guard login.visible, !refreshing(), web.requests == before,
              let count = try await web.evaluateJavaScript("window.submits") as? Int, count == 0 else {
            throw SubmissionReadError("Verification replay for "+login.portal.rawValue)
        }
        print("PASS hidden refresh, preserved verification and explicit handoff",login.portal.rawValue)
    }
}

extension PaperStore {
    @MainActor static func verifySilentRefresh() async throws {
        for portal in [Portal.cmt,.openReview] {
            let fixture = OfflineSignIn(portal)
            defer {fixture.cleanUp()}
            let store = PaperStore(seed:Snapshot(date:"尚未同步",venues:[]),cache:fixture.cache,
                                   defaults:fixture.defaults,portal:portal)
            let web = fixture.web
            web.navigationDelegate = store.navigation
            web.uiDelegate = store.login
            store.browser = web
            store.login.apply(fixture.secret,automatic:true)
            if portal == .cmt {
                store.refresh()
                try await fixture.wait(store.login,whileRefreshing:{store.refreshing},simulateSuccess:true)
                guard case .succeeded = store.status, store.snapshot.venues.first?.count == 1,
                      fixture.defaults.string(forKey:"CMT.lastSignIn") == "automatic" else {
                    throw SubmissionReadError("CMT silent sign-in failed \(store.status)")
                }
                store.refresh(quiet:true)
                try await fixture.wait(store.login,whileRefreshing:{store.refreshing})
                guard case .succeeded = store.status, !store.login.attempted,
                      fixture.defaults.string(forKey:"CMT.lastSignIn") == "session" else {
                    throw SubmissionReadError("CMT session reuse failed")
                }
                print("PASS hidden CMT manual sign-in and scheduled session reuse")
                web.page = .denied
                store.refresh(quiet:true)
                try await fixture.wait(store.login,whileRefreshing:{store.refreshing})
                guard case .failed = store.status, store.login.paused, store.snapshot.venues.first?.count == 1 else {
                    throw SubmissionReadError("CMT rejection lost pause or data")
                }
                web.page = .form
                store.refresh()
                try await fixture.wait(store.login,whileRefreshing:{store.refreshing})
                guard !store.login.attempted, !store.login.canSignIn, store.login.paused else {
                    throw SubmissionReadError("Normal refresh retried a refused password")
                }
                print("PASS CMT rejection preserves the snapshot and prevents further submissions")
                store.refresh(quiet:true,retryPaused:true)
                try await fixture.wait(store.login,whileRefreshing:{store.refreshing},simulateSuccess:true)
                guard case .succeeded = store.status, !store.login.paused else {
                    throw SubmissionReadError("Explicit CMT retry failed")
                }
                store.login.pause()
                store.login.begin(retryPaused:true)
                guard store.login.paused && store.login.canSignIn else {throw SubmissionReadError("Missing one-shot authorization")}
                store.login.finish()
                guard store.login.paused && !store.login.canSignIn else {throw SubmissionReadError("Retry survived a failed refresh")}
                print("PASS CMT one-time retry clears the saved pause only on success")
            }
            web.page = .challenge
            store.refresh(retryPaused:portal == .cmt)
            try await fixture.wait(store.login,whileRefreshing:{store.refreshing})
            guard case .failed = store.status else { throw SubmissionReadError("Expected verification") }
            try await fixture.checkHandoff(store.login,open:store.connect,refreshing:{store.refreshing})
        }
    }
}
