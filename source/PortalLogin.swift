import AppKit
import WebKit

enum Portal: String, Codable, Sendable {
    case openReview = "OpenReview", ieee = "IEEE", springer = "Springer Nature"
    case taylor = "Taylor & Francis", wiley = "Wiley", cmt = "CMT", frontiers = "Frontiers", bmj = "BMJ", scholarOne = "ScholarOne"

    static let managed:[Portal] = [.openReview,.ieee,.springer,.taylor,.wiley,.cmt,.frontiers]
    // BMJ is connected through an article ID or interactive ORCID only.
    static let tracked = managed + [Portal.bmj, .scholarOne]
    static let bmjHome = URL(string:"https://whereismypaper.bmj.com/")!
    static func bmjArticle(_ number:String) -> URL? {
        guard (3...80).contains(number.count),
              number.range(of:#"\A(?=[^\n]*[0-9])[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+)+\z"#,options:.regularExpression) != nil else {return nil}
        return Portal.bmj.authorDashboard?.appendingPathComponent(number)
    }
    var usesAuthorDashboard: Bool { self == .taylor || self == .wiley || self == .frontiers || self == .bmj || self == .scholarOne }
    var key: String {
        switch self {
        case .openReview: return "openReview"
        case .ieee: return "ieee"
        case .springer: return "springer"
        case .taylor: return "taylor"
        case .wiley: return "wiley"
        case .scholarOne: return "scholarone"
        case .bmj: return "bmj"
        case .frontiers: return "frontiers"
        case .cmt: return "cmt"
        }
    }
    var authorDashboard: URL? {
        switch self {
        case .taylor: return URL(string:"https://rp.tandfonline.com/dashboard/")
        case .bmj: return URL(string:"https://whereismypaper.bmj.com/manuscript-details")
        case .frontiers: return URL(string:"https://www.frontiersin.org/my-frontiers/overview")
        case .wiley: return URL(string:"https://authors.wiley.com/dashboard")
        default: return nil
        }
    }
    func isDashboard(_ url:URL) -> Bool {
        guard permits(url), url.host == authorDashboard?.host else { return false }
        if self == .bmj {
            if url.path == "/manuscript-details" {return true}
            return Self.bmjArticle(url.lastPathComponent)?.path == url.path
        }
        if self == .frontiers {
            return ["/my-frontiers","/my-frontiers/overview","/my-frontiers/submissions","/my-frontiers/my-submissions"].contains(url.path)
        }
        return url.path == "/dashboard"
    }
    var storeID: UUID {
        switch self {
        case .openReview: return UUID(uuidString:"9B99F252-E02B-4DFB-BF7C-37D1538E35D9")!
        case .ieee: return UUID(uuidString:"64C27807-E586-4631-BEE9-76238160D8B5")!
        case .springer: return UUID(uuidString:"E96AD23A-60D5-4E53-AB52-34F7EB934193")!
        case .taylor: return UUID(uuidString:"C090F27A-E344-42CF-B1AB-55B21F6E99B3")!
        case .cmt: return UUID(uuidString:"3021EDAC-81AB-4EA9-880C-3622BFF1E94B")!
        case .scholarOne: return UUID(uuidString:"CD59E258-23EB-4728-A9D0-2A5985D961A8")!
        case .bmj: return UUID(uuidString:"9167DC2F-5D84-45E1-A2D3-5204761E5D51")!
        case .frontiers: return UUID(uuidString:"82B165E8-A44D-44D8-98B1-9B60C79578A2")!
        case .wiley: return UUID(uuidString:"4B391C85-38F7-4804-94A8-B80B24C8D789")!
        }
    }
    func permits(_ url:URL) -> Bool {
        guard url.scheme=="https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host=url.host else { return false }
        if self == .springer {
            return ["link.springernature.com","my-profile.springernature.com","idp.springernature.com"].contains(host)
        }
        if self == .taylor {
            // Submission Portal SSO uses both brokers. Neither is a password page.
            return ["rp.tandfonline.com","accounts.taylorfrancis.com"].contains(host)
                || (host == "new-api.taylorfrancis.com" && url.path == "/user-auth/authorize")
                || (host == "api.taylorfrancis.com" && url.path == "/v2/auth/user/auth/authorize")
                || (host == "new-api.taylorfrancis.com" && (url.path == "/user-auth/callback" || url.path.hasPrefix("/user-auth/callback/")))
        }
        if self == .scholarOne { return host == "mc.manuscriptcentral.com" }
        if self == .bmj { return host == "whereismypaper.bmj.com" }
        if self == .frontiers { return host == "www.frontiersin.org" }
        if self == .wiley { return ["authors.wiley.com","wiley.scienceconnect.io"].contains(host) }
        if self == .cmt { return host == "cmt3.research.microsoft.com" }
        if self == .openReview { return host == "openreview.net" }
        return host == "ieee.org" || host.hasSuffix(".ieee.org") ||
            // Publishing Portal redirects through this SSO broker. passwordPage remains IEEE-only.
            ["usermanagement.chronoshub.tech","auth.submission.researchexchange.com","ieee.submission.researchexchange.com","ieee-rex.scienceconnect.io","scienceconnect.io"].contains(host)
    }
    // Only the interactive publisher window may follow these OAuth redirects.
    // Keep them separate from permits(), which also protects background automation.
    func isORCIDRoute(_ url: URL) -> Bool {
        guard usesAuthorDashboard, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host=url.host else { return false }
        if self == .scholarOne { return false }
        if host == "orcid.org" { return true }
        if self == .taylor {
            return host == "api.taylorfrancis.com" &&
                ["/v2/auth/user/auth/orcid","/v2/auth/user/auth/orcid/callback"].contains(url.path)
        }
        guard self == .wiley, ["wiley.scienceconnect.io","scienceconnect.io"].contains(host) else { return false }
        return ["/api/oauth/2/orcid/start","/api/oauth/2/orcid/callback",
                "/proxy/api/oauth/2/orcid/start","/proxy/api/oauth/2/orcid/callback"].contains(url.path)
    }
    func passwordPage(_ url:URL) -> Bool {
        guard permits(url) else { return false }
        if self == .cmt { return url.path == "/User/Login" && url.fragment == nil }
        if self == .taylor {
            return url.host=="accounts.taylorfrancis.com" && url.path=="/identity" &&
                url.fragment?.split(separator:"?").first == "/login"
        }
        if self == .bmj || self == .scholarOne { return false }
        if self == .frontiers { return url.path == "/people/login" && url.fragment == nil }
        if self == .wiley { return url.host=="wiley.scienceconnect.io" && url.path=="/login" }
        if self == .springer {
            return url.host == "idp.springernature.com" && ["/auth/personal","/auth/personal/springernature","/auth/personal/springernature/login","/auth/personal/springernature/password"].contains(url.path)
        }
        return self == .ieee ? url.host=="services10.ieee.org" && url.path=="/idp/SSO.saml2" :
                               url.host=="openreview.net" && url.path=="/login"
    }
}

struct AccountSecret: Codable, Sendable, Equatable {
    let account: String
    let password: String

    static func ==(lhs: Self, rhs: Self) -> Bool {
        lhs.account.utf8.elementsEqual(rhs.account.utf8) && lhs.password.utf8.elementsEqual(rhs.password.utf8)
    }

}

@MainActor
final class PortalLogin: NSObject, WKUIDelegate {
    private let defaults: UserDefaults
    private let clock: () -> Date
    private var retryingPause = false
    private(set) var pendingRetry: SubmissionRetry?
    private var reuseOnly = false

    // A retry starts at the dashboard. If the preceding attempt already sent
    // a login form, do not submit it again on an ambiguous transport failure.
    func startRefresh(retrying: Bool) {
        if !retrying { pendingRetry = nil }
        reuseOnly = retrying && (reuseOnly || attempted || identified)
    }

    func finishRefresh(_ status: SubmissionRefreshStatus, notBefore: Date?) {
        defer { finish() }
        guard SubmissionClock.enabled(defaults), !visible, !paused, !limited,
              !savingPreferences, !needsAttention, !needsLoginRepair else {
            pendingRetry = nil
            return
        }
        pendingRetry = SubmissionRetry(status, previous:pendingRetry, now:clock(), notBefore:notBefore)
        if pendingRetry == nil { reuseOnly = false }
    }
    let portal: Portal
    var profileCaption=""
    private var windowName:String {portal.rawValue+(profileCaption.isEmpty ? "" : " · "+profileCaption)}
    let accountID:UUID?
    private var accountKey:String { portal.key + (accountID.map { "."+$0.uuidString+"." } ?? "") }
    private var enabledKey:String { accountKey + "LocalAutoLogin" }
    private var pausedKey:String { accountKey + "AutoLoginPaused" }
    init(_ portal: Portal, defaults: UserDefaults = .standard, accountID:UUID?=nil, clock: @escaping () -> Date = Date.init) {
        self.accountID=accountID
        self.portal = portal
        self.defaults = defaults
        self.clock = clock
        super.init()
        migrateLimit()
    }
    private var window: NSWindow?
    private var hostObservation: NSKeyValueObservation?
    private var attemptedAt: TimeInterval?
    private(set) var needsAttention = false
    private(set) var needsLoginRepair = false
    private var openedSignIn = false
    private var identified = false
    private var identifiedAt: TimeInterval?
    private var loginPageSince: TimeInterval?
    private lazy var dataStore = WKWebsiteDataStore(forIdentifier: accountID ?? portal.storeID)
    var enabled: Bool { defaults.bool(forKey: enabledKey) }
    var paused: Bool { defaults.bool(forKey: pausedKey) }
    var attempted: Bool { attemptedAt != nil }
    // The profile is a second official entry point. Never repeat an identity
    // or password submission and never retry an identity-provider failure.
    func springerFallback(for url: URL?) -> URL? {
        guard portal == .springer else { return nil }
        guard !identified, !attempted, !recoveredDashboard,
              url?.absoluteString == "https://link.springernature.com/home/" else { return nil }
        recoveredDashboard = true
        return URL(string:"https://my-profile.springernature.com/")
    }
    var visible: Bool { window?.isVisible == true }

    func makeBrowser() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        // Login providers use deferred JavaScript for the federated redirects.
        config.preferences.inactiveSchedulingPolicy = .none
        let web = WKWebView(frame: NSRect(x:0,y:0,width:1010,height:730), configuration:config)
        web.uiDelegate = self
        return web
    }

    func begin(retryPaused:Bool = false) {
        // An explicit one-shot retry must not clear a saved pause on timeout.
        retryingPause = retryPaused && portal == .cmt && enabled && paused && !limited
        needsLoginRepair = false
        defaults.removeObject(forKey:portal.rawValue+".lastSignIn")
        needsAttention = false
        recoveredDashboard = false
        attemptedAt = nil
        openedSignIn = false
        identified = false
        identifiedAt = nil
        loginPageSince = nil
    }

    private var tracksDashboard:Bool { portal.usesAuthorDashboard || portal == .cmt }
    var dashboardConnected:Bool { tracksDashboard && defaults.bool(forKey:accountKey+"DashboardConnected") }
    func setDashboardConnected(_ value:Bool) {
        guard tracksDashboard else { return }
        defaults.set(value,forKey:accountKey+"DashboardConnected")
    }
    func signedIn() {
        setDashboardConnected(true)
        needsLoginRepair = false
        defaults.set(attempted ? "automatic" : "session", forKey:portal.rawValue+".lastSignIn")
        retryingPause = false
        clearPause()
    }

    func hide() { window?.orderOut(nil) }

    private weak var windowHint:NSTextField?
    private weak var windowRead:NSButton?
    private weak var windowHome:NSButton?
    func consoleFeedback(_ status:SubmissionRefreshStatus) {
        guard let label=windowHint else {return}
        let message:String
        var busy=false
        switch status {
        case .running(let s): message=s; busy=true
        case .partial(let s),.failed(let s): message=s
        case .succeeded(let s): message=s ?? "已读取"
        default:
            message = portal == .cmt ? "在 My Conferences 批量读取，或选择会议后切换到 Author Console" :
                portal == .scholarOne ? "在期刊官网登录后，进入 Author → Submitted Manuscripts，点「读取投稿」" :
                portal == .bmj ? "输入稿号，或用 ORCID 登录。显示结果后点「读取投稿」" : "可在官网登录页选择 ORCID，登录后读取投稿"
        }
        label.stringValue=message
        label.toolTip=message
        windowRead?.isEnabled = !busy
        windowHome?.isEnabled = !busy
    }
    var readConsole: (() -> Void)?
    var conferenceList: (() -> Void)?
    @objc private func readAuthorConsole() { readConsole?() }
    @objc private func showConferenceList() { conferenceList?() }
    func show(_ web: WKWebView) {
        pendingRetry = nil
        if window == nil {
            let w = NSWindow(contentRect: web.frame, styleMask:[.titled,.resizable,.closable,.miniaturizable],
                             backing:.buffered, defer:false)
            w.isReleasedWhenClosed = false
            if portal == .cmt || portal.usesAuthorDashboard {
                let host=NSView(frame:web.frame)
                let home=NSButton(title:portal == .cmt ? "我的会议" : portal == .scholarOne ? "选择期刊" : "重新打开",target:self,action:#selector(showConferenceList))
                let hint=NSTextField(labelWithString:"")
                hint.lineBreakMode = .byTruncatingTail
                hint.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
                let read=NSButton(title:"读取投稿",target:self,action:#selector(readAuthorConsole))
                windowHome=home; windowHint=hint; windowRead=read
                let bar=NSStackView(views:[home,hint,read])
                bar.distribution = .equalSpacing
                consoleFeedback(.idle)
                for v in [bar,web] as [NSView] { host.addSubview(v); v.translatesAutoresizingMaskIntoConstraints=false }
                NSLayoutConstraint.activate([
                    bar.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:12),
                    bar.trailingAnchor.constraint(equalTo:host.trailingAnchor,constant:-12),
                    bar.topAnchor.constraint(equalTo:host.topAnchor,constant:8),
                    web.topAnchor.constraint(equalTo:bar.bottomAnchor,constant:8),
                    web.leadingAnchor.constraint(equalTo:host.leadingAnchor),
                    web.trailingAnchor.constraint(equalTo:host.trailingAnchor),
                    web.bottomAnchor.constraint(equalTo:host.bottomAnchor)
                ])
                w.contentMinSize=NSSize(width:720,height:460)
                w.contentView=host
            } else { w.contentView = web }
            let name = windowName
            hostObservation = web.observe(\.url,options:[.initial,.new]) { [weak w] view, _ in
                let host = view.url?.host ?? "投稿登录"
                DispatchQueue.main.async { w?.title = name + " · " + host }
            }
            w.center()
            window = w
        }
        window?.title = windowName + " · " + (web.url?.host ?? "投稿登录")
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, portal.permits(url) || (visible && portal.isORCIDRoute(url)) {
            webView.load(action.request)
        }
        return nil
    }


    var onRetryReady: (() -> Void)? {
        didSet { scheduleRetryNotice() }
    }
    private var notice: Timer?
    private func scheduleRetryNotice() {
        notice?.invalidate()
        notice = nil
        guard let until, limited, onRetryReady != nil else { return }
        // Refresh the label only. Never schedule a network request.
        let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.until == until else { return }
                guard !self.limited else { self.scheduleRetryNotice(); return }
                self.clearExpiredLimit()
                self.onRetryReady?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        notice = timer
    }

    private var limitKey: String { portal.rawValue + ".loginLimit" }
    private var fallbackKey: String { limitKey + ".estimated" }
    var until: Date? { defaults.object(forKey: limitKey) as? Date }
    var limited: Bool { (until ?? .distantPast) > clock() }
    var limitMessage: String {
        if savingPreferences { return "正在保存账号，请稍后重试" }
        guard let until, until > clock() else { return "等待已结束，点击刷新重试" }
        let reason = defaults.bool(forKey: fallbackKey) ?
            "官网限流，未提供恢复时间 · 建议北京时间 " : "官网限流中 · 北京时间 "
        return reason + SubmissionUpdateTime.format(until) + " 后点刷新重试"
    }

    // An old version combined throttling with the credential-submission pause.
    // Keep independent security pauses intact on all new responses.
    private func migrateLimit() {
        guard defaults.object(forKey: limitKey) != nil else { return }
        if defaults.object(forKey: fallbackKey) == nil {
            defaults.removeObject(forKey: pausedKey)
            defaults.set(false, forKey: fallbackKey)
        }
        if !limited { clearExpiredLimit() }
    }
    private func clearExpiredLimit() {
        notice?.invalidate()
        notice = nil
        defaults.removeObject(forKey: limitKey)
        defaults.removeObject(forKey: fallbackKey)
    }

    var savingPreferences=false
    func canStartRequest() -> Bool {
        guard !savingPreferences else { return false }
        guard !limited else { return false }
        if defaults.object(forKey: limitKey) != nil { clearExpiredLimit() }
        return true
    }

    static func retryDate(_ value: String?, now: Date) -> Date? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.allSatisfy({ $0.isASCII && $0.isNumber }), let seconds = TimeInterval(value),
           seconds.isFinite, seconds >= 0 {
            return now.addingTimeInterval(seconds)
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
        return f.date(from: value)
    }
    func limit(_ value: String? = nil) {
        pendingRetry = nil
        let now = clock()
        let supplied = Self.retryDate(value, now: now)
        // No timer initiates a new request. An unspecified retry time gets a five-minute local backoff.
        let retry = supplied.map { max($0, now.addingTimeInterval(1)) } ?? now.addingTimeInterval(300)
        if !limited || (supplied != nil && (defaults.bool(forKey: fallbackKey) || retry > (until ?? now))) {
            defaults.set(retry, forKey: limitKey)
            defaults.set(supplied == nil, forKey: fallbackKey)
            scheduleRetryNotice()
        }
    }

    func checkLimit() throws {
        if limited { throw SubmissionReadError(limitMessage) }
    }
    // Credentials belong to this portal only. Completing a refresh clears the
    // attempt state, not the credentials supplied for this app session.
    private(set) var sessionAccount: AccountSecret?
    private var hasLogin:Bool { sessionAccount != nil || MacAutoLogin.configured }
    func finish() { retryingPause=false }
    // Older builds persisted a pause even before the form was clicked.
    // Only an explicit retry may clear such an ambiguous marker.
    func retryLegacyIEEE() {
        guard portal == .ieee, enabled, paused, hasLogin, !limited,
              !defaults.bool(forKey: pausedKey+".confirmed") else { return }
        enable()
    }
    var canSignIn: Bool { enabled && (!paused || retryingPause) && !limited && !savingPreferences && hasLogin }
    private func clearPause() {
        defaults.removeObject(forKey:pausedKey)
        defaults.removeObject(forKey:pausedKey+".confirmed")
    }
    var recoveredDashboard = false
    func enable() {
        defaults.set(true, forKey:enabledKey)
        clearPause()
    }
    func pause() {
        pendingRetry = nil
        retryingPause = false
        defaults.set(true,forKey:pausedKey)
        defaults.set(true,forKey:pausedKey+".confirmed")
    }
    func disable() { pendingRetry=nil; needsLoginRepair=false; defaults.set(false,forKey:enabledKey) }
    func apply(_ record: AccountSecret?, automatic: Bool) {
        sessionAccount=record
        if automatic && record != nil {
            enable()
        } else {
            disable()
            if record == nil {
                clearPause()
                setDashboardConnected(false)
                if portal == .cmt { defaults.removeObject(forKey:portal.rawValue+".lastSignIn") }
            }
        }
    }
    func restoreSession(_ record: AccountSecret?) { sessionAccount=record }
    func credential() throws -> AccountSecret {
        guard enabled, !paused, !limited, let sessionAccount else {
            throw SubmissionReadError("请点 ↗ 在官网手动登录后刷新")
        }
        return sessionAccount
    }
    func clear(_ views:[WKWebView]) async {
        pendingRetry = nil
        hide()
        window?.contentView = nil
        hostObservation = nil
        window = nil
        views.forEach { $0.stopLoading() }
        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince:.distantPast)
    }
    // Only classifications leave the web view. Never copy page text, URLs with
    // query strings, authentication tokens or input values into diagnostic output.
    static let classify = #"""
    const text = (document.body?.innerText || '').toLowerCase();
    if (/too many (?:requests|attempts|login|access)|rate[ -]?limit|(?:access|request|login|attempt) limit|temporarily (?:blocked|locked)|try again (?:later|in [0-9])|访问次数过多|请求过于频繁|请求次数过多|操作频繁/.test(text)) return 'limit';
    const visible = e => !!e?.getClientRects().length;
    if (location.origin==='https://cmt3.research.microsoft.com' && location.pathname==='/User/Login' &&
        [...document.querySelectorAll('#loginForm .alert-danger')].some(visible)) return 'denied';
    if (/邮箱或密码错误|密码不正确|邮箱或密码不正确|invalid email or password|incorrect (?:email|password|username)|invalid (?:credentials|username|password|email|user name)|password is incorrect|authentication failed|account (?:is )?locked|wrong password|sign in unsuccessful|password combination.{0,50}does not match|unable to sign in|username or password (?:is|are) (?:incorrect|invalid)/.test(text)) return 'denied';
    if (/\bcaptcha\b|人机验证|验证码|one.time (?:passcode|password)|verification code|enter (?:the |a )?code|two.factor authentication|multi.factor authentication|verify (?:your|the) identity|additional verification|security code|check your (?:email|inbox)|verify it.s you|authenticator app/.test(text)
      || [...document.querySelectorAll('input[autocomplete="one-time-code"],iframe[title*="captcha" i],iframe[title*="challenge" i]')].some(visible)) return 'verify';
    if (/access denied|request blocked|forbidden|not authorized|browser (?:is )?not supported/.test(text)) return 'blocked';
    if (/session (?:has )?expired|unexpected error|something went wrong|unable to process|bad request|system error/.test(text)) return 'expired';
    if (visible(document.querySelector('input[type=password]'))) return 'form';
    if (document.querySelector('input[name=SAMLResponse],input[name=SAMLRequest]')) return 'handoff';
    if ([...document.querySelectorAll('button,input[type=submit],a')].some(e => visible(e) && /^(?:continue|proceed|next|accept|继续|下一步)$/i.test((e.innerText || e.value || '').trim()))) return 'action';
    if (document.querySelector('iframe')) return 'frame';
    if (!text.trim()) return 'blank';
    return 'redirect';
    """#
    static let validate = #"""
    const isTF = provider === 'Taylor & Francis';
    const isWiley = provider === 'Wiley';
    const isFrontiers = provider === 'Frontiers';
    const publisherForm = isTF || isWiley || isFrontiers;
    const isSN = provider === 'Springer Nature';
    const isOR = provider === 'OpenReview';
    const isCMT = provider === 'CMT';
    const trusted = () => window===window.top && !location.username && !location.password &&
      (isTF ? location.origin==='https://accounts.taylorfrancis.com' && /^\/identity\/?$/.test(location.pathname) && location.hash.split('?')[0]==='#/login'
            : isFrontiers ? location.origin==='https://www.frontiersin.org' && location.pathname==='/people/login' && !location.hash
            : isWiley ? location.origin==='https://wiley.scienceconnect.io' && location.pathname==='/login' && !location.hash.replace(/^#$/,'')
            : isSN ? location.origin==='https://idp.springernature.com' && /^\/auth\/personal(?:\/springernature(?:\/(?:login|password))?)?$/.test(location.pathname)
            : isCMT ? location.origin==='https://cmt3.research.microsoft.com' && location.pathname==='/User/Login' && !location.hash
            : isOR ? location.origin==='https://openreview.net' && location.pathname==='/login'
            : provider==='IEEE' && location.origin==='https://services10.ieee.org' && location.pathname==='/idp/SSO.saml2');
    if (!trusted()) return 'manual';
    const classify = () => {
    """# + "\n" + classify + "\n" + #"""
    };
    const visible = e => !!e?.getClientRects().length && !e.disabled && !e.readOnly;
    const user = document.querySelector(isTF ? 'input#inputEmail[name="inputEmail"]' :
      isFrontiers ? 'input[name="emailAddress"]:is(:not([type]),[type=text],[type=email])' : isWiley ? 'input[name="email"],input#email-input,input[autocomplete="username"]' : isCMT ? '#loginForm #emailTextbox' : isOR ? '#email-input' : isSN ? 'input[type="email"],input[name="username"],input[name="email"]' : 'input[name="pf.username"]');
    const secret = document.querySelector(publisherForm ? 'input[type="password"]:not([autocomplete="new-password"])' : isCMT ? '#loginForm #passwordTextbox' : isOR ? '#password-input' : isSN ? 'input[type="password"]:not([autocomplete="new-password"])' : 'input[name="pf.pass"]');
    if (isSN && /create (?:your |an? )?account|reset your password|create (?:a |your )?password/i.test(document.querySelector('h1')?.innerText||'')) return 'manual';
    if (publisherForm && (/reset|sign\s*up|register|new password|注册|找回密码|重置密码/i.test(document.querySelector('h1')?.innerText||'') ||
        document.querySelector('input[autocomplete="new-password"],input[autocomplete="one-time-code"]'))) return 'manual';
    const wileyStep = isWiley && !document.querySelector('input[type=password]') && visible(user) && user.name==='email';
    const identify = wileyStep || isSN && visible(user) && !document.querySelector('input[type=password]') &&
       /log\s*in|sign\s*in|enter your email/i.test(document.querySelector('h1')?.innerText || '');
    // The password step must identify the same account, even with a hidden email.
    const fixedAccount = (isSN || isWiley) && !visible(user) && (user?.type==='hidden' || isWiley && (user?.readOnly || user?.disabled)) && !!user.value;
    if (!identify && ((!visible(user) && !fixedAccount) || !visible(secret) || secret.type!=='password' || user.form!==secret.form)) return 'wait';
    const form=identify ? user.form : secret.form;
    const submit = [...(form || document).querySelectorAll('button,input[type="submit"],input[type="image"],input[type="button"]')].find(e => {
       if (!e.getClientRects().length || e.form !== form) return false;
       const label=(e.innerText || (e.type==='image' ? e.alt : e.value) || e.getAttribute?.('aria-label') || e.title || '').trim();
       if (isCMT) return e.type==='submit' && /^log\s*in$/i.test(label);
       if (isTF) return e.type==='submit' && e.id==='loginBtn' && /^(login|log in|登录)$/i.test(label);
       if (isFrontiers) return e.type==='submit' && e.id==='button-login' &&
          secret?.name==='password' && /^log in with email$/i.test(label);
       if (isWiley) return e.type==='submit' && (identify ? e.id==='sign-in-btn' && /^(continue|next|继续|下一步)$/i.test(label) : /^(log\s*in|sign\s*in|continue|登录|继续)$/i.test(label));
       return identify ? /^(?:continue|next)$/i.test(label) : isOR ? /^login to openreview$/i.test(label) : isSN ? /^(?:log\s*in|sign\s*in|continue)$/i.test(label) : /^sign\s*in$/i.test(label);
    });
    const valid = () => trusted() && user.isConnected &&
      (identify ? ['action','redirect'].includes(classify()) && !document.querySelector('input[type=password]') :
        classify()==='form' && secret.isConnected && secret.form===form) && user.form===form && submit?.isConnected && submit.form===form &&
      (publisherForm ? form && (!form.getAttribute('action') || form.getAttribute('action')==='#') &&
          new URL(form.action || location.href).origin===location.origin && !submit.hasAttribute('formaction') &&
          !form.target && !submit.formTarget && (identify || form.querySelectorAll('input[type=password]').length===1) :
       isCMT ? form?.id==='loginForm' && form.method==='post' && !form.getAttribute('action') &&
          new URL(form.action).origin===location.origin && !form.target && !submit.formTarget &&
          !submit.hasAttribute('formaction') && form.querySelectorAll('input[type=password]').length===1 :
       isOR ? submit.type==='button' && (!form || !form.hasAttribute('action')) :
       (!isSN || identify || form?.querySelectorAll('input[type=password]').length===1) && form?.method.toLowerCase()==='post' && new URL(form.action).origin===location.origin) &&
      (!submit.hasAttribute('formaction') || new URL(submit.formAction).origin===location.origin) &&
      (!submit.hasAttribute('formmethod') || submit.formMethod.toLowerCase()==='post');
    if (!valid() || secret?.value) return 'manual';
    """# + "\n"
    static let fill = #"""
    if (publisherForm && (user.value && user.value.toLowerCase()!==account.toLowerCase() || document.activeElement===secret && secret?.value)) return 'manual';
    if (!publisherForm && user.value && (user.value !== account || document.activeElement===user || document.activeElement===secret)) return 'manual';
    const put = (field,value) => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(field,value);
        field.dispatchEvent(new Event('input',{bubbles:true}));
        field.dispatchEvent(new Event('change',{bubbles:true}));
    };
    // These portals use script-handled forms with no POST action.
    // Allow their handlers to run but never a native GET containing credentials.
    const clickLogin = () => {
        if (!publisherForm) { submit.click(); return; }
        const prevent = event => event.preventDefault();
        form.addEventListener('submit',prevent,true);
        try { submit.click(); } finally { form.removeEventListener('submit',prevent,true); }
    };
    if (!fixedAccount) put(user,account);
    const matches = () => fixedAccount && isWiley ? user.value.toLowerCase()===account.toLowerCase() : user.value===account;
    if (publisherForm) await new Promise(resolve=>setTimeout(resolve,150));
    if (identify) {
        if (!valid() || !visible(submit) || !matches() || password) return 'manual';
        clickLogin();
        return 'identified';
    }
    if (!valid() || secret.value || !matches()) return 'manual';
    put(secret,password);
    await new Promise(resolve => setTimeout(resolve,180));
    if (!valid() || !visible(submit) || !matches() || secret.value!==password) {
        put(secret,''); return 'manual';
    }
    clickLogin();
    return 'submitted';
    """#
    func advance(_ web:WKWebView) async throws {
        guard let url=web.url,portal.permits(url) else { return }
        try checkLimit()
        let now=ProcessInfo.processInfo.systemUptime
        if loginPageSince == nil { loginPageSince=now }
        let site=portal.rawValue
        let manual=SubmissionReadError(site+" 需要确认，请点 ↗ 完成后刷新")
        if portal == .ieee, !attempted, ["www.ieee.org","ieee.org"].contains(url.host),
           url.path == "/profile/public/createwebaccount/showCreateAccount.html" {
            if openedSignIn { return }
            let js = #"""
            if (!['https://www.ieee.org','https://ieee.org'].includes(location.origin) ||
                location.pathname !== '/profile/public/createwebaccount/showCreateAccount.html') return false;
            const link = [...document.querySelectorAll('a')].find(a => /^sign in(?:\s|$)/i.test(a.innerText.trim()) && a.getClientRects().length);
            if (!link) return false;
            link.click(); return true;
            """#
            openedSignIn = (try? await web.callAsyncJavaScript(js,arguments:[:],in:nil,contentWorld:.defaultClient)) as? Bool == true
            return
        }
        let state = (try? await web.callAsyncJavaScript(Self.classify,arguments:[:],in:nil,contentWorld:.defaultClient) as? String) ?? "loading"
        guard web.url == url,!web.isLoading else { return }
        switch state {
        case "limit": limit(); throw SubmissionReadError(limitMessage)
        case "denied":
            needsAttention = true
            if enabled { pause() }
            throw SubmissionReadError(site+" 拒绝登录，请点 ↗ 检查官网登录状态")
        case "verify","blocked":
            needsAttention = true
            if enabled { pause() }
            throw SubmissionReadError(site+" 要求安全验证，请点 ↗ 在官网完成")
        default: break
        }
        if let attemptedAt {
            let elapsed=now-attemptedAt
            if state=="form", elapsed>10 {
                throw SubmissionReadError(site+" 仍停留在登录表单，请点 ↗ 检查官网提示")
            }
            if state=="action", elapsed>6 { throw manual }
            if portal == .ieee, !recoveredDashboard, elapsed>12, ["blank","redirect","expired","handoff"].contains(state) {
                // Resume from the relying party, without replaying the SSO POST.
                recoveredDashboard=true
                web.load(URLRequest(url:IEEEStore.dashboard,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:40))
                return
            }
            if elapsed>46 { throw SubmissionReadError(site+" 登录跳转未完成，请点 ↗ 查看官网提示") }
            return
        }
        guard portal.passwordPage(url) else {
            if now-(loginPageSince ?? now)>35 { throw manual }
            return
        }
        guard !reuseOnly,enabled,hasLogin else { throw SubmissionReadError(site+" 会话已过期，请点 ↗ 手动登录后刷新") }
        guard !paused || retryingPause else { throw SubmissionReadError(site+" 已暂停自动提交，请点 ↗ 验证或在首选项更正账号密码") }
        let args=["provider":site]
        let ready = try? await web.callAsyncJavaScript(Self.validate+"return identify ? 'identify' : 'ready';",arguments:args,in:nil,contentWorld:.defaultClient) as? String
        let identifying = ready=="identify"
        if identifying && identified {
            if portal == .wiley, let identifiedAt, now-identifiedAt > 12 {
                throw SubmissionReadError("Wiley 仍停留在邮箱页，请在官网继续登录或选择 ORCID")
            }
            if now-(loginPageSince ?? now)>35 { throw manual }
            return
        }
        guard ready=="ready" || identifying else {
            if now-(loginPageSince ?? now)>20 { throw manual }
            return
        }
        // A valid session never reads the Keychain. Only the validated sign-in
        // form can request the selected portal's secret, once per refresh.
        let credential:AccountSecret
        if let sessionAccount {
            credential=sessionAccount
        } else {
            let provider=portal, profileID=accountID
            guard canSignIn, MacAutoLogin.unlocked else {
                throw SubmissionReadError(site+" 请解锁 Mac 后刷新")
            }
            do {
                credential=try await Task.detached(priority:.userInitiated) {
                    try MacAutoLogin.read(provider,at:AccountVault.location,accountID:profileID)
                }.value
            } catch {
                guard MacAutoLogin.unlocked else {throw SubmissionReadError(site+" 请解锁 Mac 后刷新")}
                needsLoginRepair = true
                throw SubmissionReadError(site+" 无法读取钥匙串，请点「恢复自动登录」")
            }
            guard MacAutoLogin.unlocked else {throw SubmissionReadError(site+" 请解锁 Mac 后刷新")}
        }
        try checkLimit()
        try Task.checkCancellation()
        guard web.url==url,!web.isLoading,(!visible || portal != .openReview),canSignIn,!attempted else { throw manual }
        if identifying {
            identified=true
            identifiedAt=now
            let result = try? await web.callAsyncJavaScript(Self.validate+Self.fill,
                arguments:["account":credential.account,"password":"","provider":site],in:nil,contentWorld:.defaultClient) as? String
            if result=="manual" || result=="wait" { throw manual }
            return
        }
        attemptedAt=ProcessInfo.processInfo.systemUptime
        // One submission per refresh. Only an actual rejection or challenge
        // may pause future logins; a slow redirect is not a refusal.
        let result = try? await web.callAsyncJavaScript(Self.validate+Self.fill,
            arguments:["account":credential.account,"password":credential.password,"provider":site],in:nil,contentWorld:.defaultClient) as? String
        if result=="manual" || result=="wait" {
            retryingPause=false
            attemptedAt=nil
            throw manual
        }
    }
}
