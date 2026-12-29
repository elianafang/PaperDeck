
// All top-level loads resolve to local fixture pages, including the sign-in form.
@MainActor
private final class OfflineIEEE: WKWebView {
    enum Page { case dashboard, login, challenge, denied, wrongAccount }
    var page = Page.dashboard
    var requests = 0

    override func load(_ request: URLRequest) -> WKNavigation? {
        requests += 1
        let address: URL
        let content: String
        switch page {
        case .dashboard, .wrongAccount:
            address = IEEEStore.dashboard
            let id = page == .dashboard ? "ABC-0007" : "XYZ-0055"
            content = """
            <main><h1>My Manuscripts</h1><article>
            <h3>Submitted</h3><div>\(id)</div><div>Example background paper</div>
            <div>IEEE Example</div><div>Created</div><div>1 Jan 2026</div>
            <button>View Submission</button></article></main>
            """
        case .login, .challenge, .denied:
            address = URL(string:"https://services10.ieee.org/idp/SSO.saml2")!
            content = """
            <p>\(page == .challenge ? "Verification code" : page == .denied ? "Incorrect password" : "Sign in")</p>
            <form action="/login" method="post"><input name="pf.username"><input name="pf.pass" type="password">
            <input type="submit" value="Sign in"></form>
            <script>
            window.submits=0;
            document.forms[0].onsubmit = event => { event.preventDefault(); window.submits++ };
            </script>
            """
        }
        return loadHTMLString("""
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; form-action 'none'; script-src 'unsafe-inline'">
            \(content)
            """,baseURL:address)
    }
}

extension IEEEStore {
    @MainActor static func verifyBackground() async throws {
        let key = "fixture.ieee." + UUID().uuidString
        let defaults = UserDefaults(suiteName:key)!
        defer { defaults.removePersistentDomain(forName:key) }
        let cache = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("sample.json")
        let store = IEEEStore(cache:cache,defaults:defaults)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let web = OfflineIEEE(frame:NSRect(x:0,y:0,width:1000,height:720),configuration:config)
        web.navigationDelegate = store.navigation
        web.uiDelegate = store.login
        store.browser = web
        let sample = AccountSecret(account:"sample@example.invalid",password:"fixture-only")
        func check(_ page: OfflineIEEE.Page, quiet: Bool, success: Bool) async throws {
            store.login.apply(sample,automatic:true)
            web.page = page
            store.refresh(quiet:quiet)
            for _ in 0..<150 {
                try await Task.sleep(nanoseconds:100_000_000)
                guard !store.login.visible else { throw SubmissionReadError("Unexpected window on \(page)") }
                if !store.refreshing { break }
                if page == .login, web.page == .login, store.login.attempted,
                   let count = try? await web.evaluateJavaScript("window.submits") as? Int, count == 1 {
                    web.page = .dashboard
                    _ = web.load(URLRequest(url:IEEEStore.dashboard))
                }
            }
            switch (store.status, success) {
            case (.succeeded,true), (.failed,false): break
            default: throw SubmissionReadError("Unexpected status for \(page): \(store.status)")
            }
            guard store.snapshot?.manuscripts.map(\.number) == ["ABC-0007"] else {
                throw SubmissionReadError("Snapshot replaced on \(page)")
            }
            print("PASS hidden IEEE",page,quiet ? "scheduled" : "manual", "and retained snapshot")
        }
        try await check(.dashboard,quiet:true,success:true)
        try await check(.login,quiet:false,success:true)
        try await check(.wrongAccount,quiet:false,success:false)
        try await check(.denied,quiet:true,success:false)
        try await check(.challenge,quiet:false,success:false)
        let before = web.requests
        defer {store.login.hide()}
        store.connect()
        guard store.login.visible, web.requests == before, !store.refreshing,
              let count = try await web.evaluateJavaScript("window.submits") as? Int, count == 0 else {
            throw SubmissionReadError("Verification page did not survive explicit open")
        }
        print("PASS only an explicit open shows the original challenge, no form replay")
    }
}

extension IEEEStore {
    @MainActor static func verifySilentPublishers() async throws {
        for portal in [Portal.springer, .wiley, .taylor] {
            let fixture = OfflineSignIn(portal)
            defer { fixture.cleanUp() }
            let store = IEEEStore(portal:portal,cache:fixture.cache,defaults:fixture.defaults)
            store.browser = fixture.web
            fixture.web.navigationDelegate = store.navigation
            fixture.web.uiDelegate = store.login
            if portal.usesAuthorDashboard {
                store.login.setDashboardConnected(true)
                fixture.web.page = .form
                store.refresh()
                try await fixture.wait(store.login, whileRefreshing:{store.refreshing})
                guard case .failed = store.status, !store.login.attempted else {
                    throw SubmissionReadError("Unexpected expired session outcome for " + portal.rawValue)
                }
                print("PASS hidden manual refresh without credentials",portal.rawValue)
            }
            store.login.apply(fixture.secret,automatic:true)
            fixture.web.page = .challenge
            store.refresh()
            try await fixture.wait(store.login, whileRefreshing:{store.refreshing})
            guard case .failed = store.status else { throw SubmissionReadError("Expected verification") }
            try await fixture.checkHandoff(store.login, open:store.connect, refreshing:{store.refreshing})
        }
    }
}
