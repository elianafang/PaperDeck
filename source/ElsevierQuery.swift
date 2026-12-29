import SwiftUI
import WebKit

// A draft lives only for the duration of the native query window.
struct ElsevierQueryInput {
    var number = ""
    var lastName = ""
    var firstName = ""
    var consent = false

    // The publisher decides which identifiers and names are valid, including R1/R2.
    var valid: Bool {
        consent && [number, lastName, firstName].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // The status page may show a later revision when queried with a base number.
    // Compare only after submission. Never modify a supplied or returned number.
    func matches(_ result: String) -> Bool {
        let requested = number.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let actual = result.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !requested.isEmpty, actual.hasPrefix(requested) else { return false }
        let remainder = actual.dropFirst(requested.count)
        return remainder.isEmpty || (remainder.first == "R" && remainder.count > 1 && remainder.dropFirst().allSatisfy(\.isNumber))
    }
}

@MainActor
final class ElsevierQuerySession {
    static let terms = "https://www.elsevier.cn/legal/elsevier.com-terms-and-conditions-chinese"
    static let privacy = "https://www.elsevier.cn/legal/privacy-policy-zh-cn"
    let web: WKWebView
    private let navigation = SubmissionNavigation()
    private var limited = false
    var onLimit: (Double?) -> Void = { _ in }

    init(dataStore: WKWebsiteDataStore? = nil) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore ?? .nonPersistent()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 440, height: 480), configuration: config)
        web.navigationDelegate = navigation
        navigation.allowedMainURL = Self.permits
        navigation.interactiveSignIn = Self.permits
        navigation.onLimit = { [weak self] value in
            self?.limited = true
            self?.onLimit(Double(value ?? ""))
        }
    }

    static func permits(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ElsevierLinks.secure(parts), parts.host == ElsevierLinks.china else { return false }
        return parts.percentEncodedPath == ElsevierLinks.query.path || parts.percentEncodedPath == ElsevierLinks.statusPath
    }

    private(set) var showingVerification = false
    private(set) var returnedToForm = false

    func stop() {
        web.stopLoading()
        web.navigationDelegate = nil
    }

    func reveal() { showingVerification = true }

    func search(_ input: ElsevierQueryInput, saved: URL? = nil, verify: () throws -> Void) async throws -> (URL, ElsevierPaper) {
        guard let file = Bundle.main.url(forResource: "ElsevierPortal", withExtension: "js"),
              let reader = try? String(contentsOf: file, encoding: .utf8) else {
            throw SubmissionReadError("找不到 Elsevier 查询组件。")
        }
        let entry = saved ?? ElsevierLinks.query
        guard Self.permits(entry), (saved == nil ? input.valid : entry.path == ElsevierLinks.statusPath) else {
            throw SubmissionReadError("请核对稿号、通讯作者姓名和授权。")
        }
        navigation.load(entry, in: web)
        return try await waitForPaper(input, reader: reader, direct: saved != nil, verify: verify)
    }

    // Inspect the visible page only. A challenge is always completed by the user.
    static func probe(reader: String) -> String {
        #"""
    if (location.origin !== 'https://webapps.elsevier.cn' || window !== top) return 'blocked';
    const text = document.body?.innerText || '';
    const visible = el => el.getClientRects().length && getComputedStyle(el).visibility !== 'hidden';
    // Read only visible publisher feedback, never the form's static instructions.
    const rate = /too many requests|访问过于频繁|请求过于频繁|操作频繁|查询次数已达|查询次数过多|查询过于频繁/i;
    const missing = /未找到.{0,6}(论文|稿件)|暂无记录|未查询到|查询无结果|查询不到|信息不匹配|没有找到|未匹配到|未查到|没有查到|查询失败|no (matching )?(results|manuscripts)/i;
    // Use the same visible-challenge check as the other clients before reading a paper.
    const result = \#(reader);
    if (result && JSON.parse(result).verification) return 'verify';
    const selectors = [
        '.ant-form-item-explain-error', '.ant-message-error', '.ant-message-warning',
        '.ant-alert-error', '.ant-alert-warning', '.ant-notification-notice-description',
        '.ant-modal-confirm-body', '.ant-modal-body', '.ant-result-error .ant-result-title',
        '.ant-result-subtitle', '[role=alert]', '[data-cy*="error"]'
    ];
    for (const selector of selectors) {
        const errors = [...document.querySelectorAll(selector)].filter(visible)
            .map(el => el.innerText.trim()).filter(Boolean);
        if (errors.length) {
            const message = [...new Set(errors)].join('\n');
            return (rate.test(message) ? 'limit:' : 'error:') + message;
        }
    }
    const line = text.split('\n').map(x=>x.trim()).find(x=>rate.test(x) || missing.test(x));
    if (line) return (rate.test(line) ? 'limit:' : 'error:') + line;
    if (location.pathname === '/st-wechat/manuscript-status') return result || 'waiting';
    if (location.pathname !== '/st-wechat/manuscript-query') return 'blocked';
    const button = document.querySelector('button#query[data-cy="query-button-submit"]');
    if (!button || !document.querySelector('#manuscriptNumber')) return 'waiting';
    return button.disabled ? 'form' : 'ready';
    """#
    }

    // Values are passed separately from code. Bind to the publisher's named fields,
    // verify both policy links, and never replay the submission after navigation.
    static let submit = #"""
    if (window !== top || location.origin !== 'https://webapps.elsevier.cn' ||
        location.pathname !== '/st-wechat/manuscript-query' || consent !== true) return 'blocked';
    const fields = ['manuscriptNumber', 'lastName', 'firstName'].map((id,i) =>
        document.querySelector('input#'+id+'[data-cy="query-input-'+['number','last-name','first-name'][i]+'"]'));
    const agree = document.querySelector('input[type=checkbox][data-cy="query-checkbox-terms"]');
    const button = document.querySelector('button#query[data-cy="query-button-submit"]');
    if (!agree || !button || fields.some(el=>!el || el.type!=='text' || el.disabled || el.readOnly) ||
        document.querySelector('a[data-cy="query-link-terms"]')?.href !== terms ||
        document.querySelector('a[data-cy="query-link-privacy"]')?.href !== privacy) return 'blocked';
    if (phase === 'fill') {
        fields.forEach((el,i)=>{
            Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,values[i]);
            el.dispatchEvent(new Event('input',{bubbles:true}));
            el.dispatchEvent(new Event('change',{bubbles:true}));
        });
        if (!agree.checked) agree.click();
        return 'filled';
    }
    if (phase !== 'submit' || button.disabled || !agree.checked ||
        !fields.every((el,i)=>el.value===values[i])) return 'invalid';
    button.click();
    return 'sent';
    """#

    func waitForPaper(_ input: ElsevierQueryInput, reader: String, direct: Bool, verify: () throws -> Void) async throws -> (URL, ElsevierPaper) {
        let probe = Self.probe(reader: reader)
        let clock = ContinuousClock()
        var deadline = clock.now + .seconds(35)
        var filled = false, submitted = false, verifying = false
        let changed = SubmissionReadError("官网查询页面暂时不可用，请稍后再试。")
        let throttled = SubmissionReadError("Elsevier 暂时限流，请稍后再试。")
        while clock.now < deadline {
            try await Task.sleep(nanoseconds: 300_000_000)
            if showingVerification && !verifying {
                verifying = true
                deadline = clock.now + .seconds(180)
            }
            if let failure = navigation.failure, !web.isLoading && web.url == nil { throw failure }
            guard !web.isLoading, let page = web.url else { continue }
            guard Self.permits(page) else { throw changed }
            let state = try? await web.callAsyncJavaScript(probe, arguments: [:], in: nil, contentWorld: .defaultClient) as? String
            try Task.checkCancellation()
            guard web.url == page, !web.isLoading else { continue }
            if let state, let separator = state.firstIndex(of: ":") {
                let kind = state[..<separator]
                if kind == "limit", !limited { onLimit(nil) }
                if kind == "limit" || kind == "error" {
                    throw SubmissionReadError(String(state[state.index(after: separator)...]))
                }
            }
            if limited { throw throttled }
            if let failure = navigation.failure { throw failure }
            switch state {
            case "verify":
                if !verifying {
                    verifying = true
                    deadline = clock.now + .seconds(180)
                    try verify()
                }
            case "blocked": throw changed
            case let raw? where raw.hasPrefix("{"):
                guard direct || submitted || verifying else { throw changed }
                let result = try JSONDecoder().decode(ElsevierReadResult.self, from: Data(raw.utf8))
                if let error = result.error { throw SubmissionReadError(error) }
                guard let paper = result.paper, !paper.title.isEmpty, !paper.status.isEmpty, !paper.publication.isEmpty,
                      input.matches(paper.number) else {
                    throw SubmissionReadError("返回的稿号不一致，未保存本次结果。")
                }
                return (ElsevierLinks.destination(page.absoluteString) ?? ElsevierLinks.query, paper)
            case "form", "ready":
                if direct {
                    returnedToForm = true
                    throw SubmissionReadError("请重新填写通讯作者姓名查询。")
                }
                guard !submitted, !showingVerification, input.valid else { continue }
                if filled && state != "ready" { continue }
                let args: [String: Any] = ["phase": filled ? "submit" : "fill",
                    "values": [input.number, input.lastName, input.firstName], "consent": input.consent,
                    "terms": Self.terms, "privacy": Self.privacy]
                // Mark before the click. A synchronous redirect may destroy the JS context.
                submitted = filled
                let action = try? await web.callAsyncJavaScript(Self.submit, arguments: args, in: nil, contentWorld: .defaultClient) as? String
                if action == "blocked" || action == "invalid" { throw changed }
                if !submitted {
                    guard action == "filled" else { throw changed }
                    filled = true
                }
            default: break
            }
        }
        throw SubmissionReadError(verifying ? "验证超时，请重新查询。" : "查询超时，请稍后再试。")
    }
}

@MainActor
final class ElsevierQueryWindow: NSObject, ObservableObject, NSWindowDelegate {
    @Published var draft = ElsevierQueryInput()
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var verification: WKWebView?
    private var window: NSWindow?
    var dataStore: WKWebsiteDataStore?
    private var session: ElsevierQuerySession?
    private var task: Task<Void,Never>?
    var canRequest: () -> Bool = { true }
    var onLimit: (Double?) -> Void = { _ in }
    var receive: ((URL, ElsevierPaper) throws -> Void)?
    var closed: () -> Void = {}

    func show() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(origin: .zero, size: contentSize),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.title = "PaperDeck · Elsevier"
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.contentView = NSHostingView(rootView: ElsevierQueryForm(model: self))
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // Attach the running result page to the window without loading it a second time.
    func prepareChallenge(_ request: ElsevierQuerySession, number: String) {
        draft.number = number
        session = request
        busy = true
        showVerification()
    }

    func cancel() { window?.close() }

    var contentSize: NSSize {
        guard verification != nil else { return ElsevierQueryForm.size }
        let available = window?.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? 720
        return NSSize(width:560, height:min(640,max(440,available-80)))
    }

    func showVerification() {
        guard let session, busy else { return }
        session.reveal()
        verification = session.web
        window?.setContentSize(contentSize)
        window?.center()
        if window != nil { show() }
    }

    func windowWillClose(_ notification: Notification) {
        task?.cancel()
        session?.stop()
        task = nil
        session = nil
        verification = nil
        window?.contentView = nil
        window = nil
        draft = .init()
        closed()
    }

    func submit() {
        guard !busy, draft.valid else { return }
        guard canRequest() else {
            if message.isEmpty { message = "Elsevier 暂时限流，请稍后再试。" }
            return
        }
        let input = draft
        message = ""
        busy = true
        let request = ElsevierQuerySession(dataStore: dataStore)
        request.onLimit = onLimit
        session = request
        task = Task { [weak self] in
            defer { request.stop() }
            do {
                let (address, paper) = try await request.search(input) { [weak self] in
                    self?.showVerification()
                }
                try Task.checkCancellation()
                guard let self, let receive else { return }
                try receive(address, paper)
                window?.close()
            } catch {
                guard !Task.isCancelled, let self else { return }
                verification = nil
                window?.setContentSize(contentSize)
                message = (error as? SubmissionReadError)?.message ?? "暂时无法读取稿件，请稍后再试。"
                busy = false
                session = nil
                task = nil
            }
        }
    }
}

private struct VerificationPage: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct ElsevierQueryForm: View {
    static let size = NSSize(width: 456, height: 440)
    @ObservedObject var model: ElsevierQueryWindow
    @FocusState private var focus: Field?
    private enum Field { case number, last, first }
    private let rose = Color(red: 0.94, green: 0.25, blue: 0.51)
    private func field(_ label: String, _ hint: String, _ value: Binding<String>, _ tag: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("*").foregroundStyle(rose).accessibilityHidden(true)
                Text(label).font(.system(size: 14, weight: .semibold))
            }
            TextField("", text: value)
                .accessibilityLabel(label).accessibilityHint(hint)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .focused($focus, equals: tag)
            Text(hint).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var message: some View {
        Text(verbatim: model.message).font(.system(size: 12)).foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let web = model.verification {
                Text("请完成 Elsevier 验证，完成后自动读取稿件 \(model.draft.number)。")
                    .font(.headline).padding(16)
                VerificationPage(web: web)
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Text("论文查询").font(.system(size: 22, weight: .bold))
                        .frame(maxWidth: .infinity)
                    field("Manuscript Number", "将按你填写的完整稿号查询。", $model.draft.number, .number)
                    field("Last Name", "通讯作者在 Editorial Manager 登记的英文姓。", $model.draft.lastName, .last)
                    field("First Name", "通讯作者在 Editorial Manager 登记的英文名。", $model.draft.firstName, .first)
                    HStack(spacing: 4) {
                        Toggle("我同意 Elsevier", isOn: $model.draft.consent).toggleStyle(.checkbox)
                        Link("条款与条件", destination: URL(string: ElsevierQuerySession.terms)!)
                        Text("及")
                        Link("隐私政策", destination: URL(string: ElsevierQuerySession.privacy)!)
                    }
                }
                .disabled(model.busy)
                .padding(.horizontal, 24).padding(.top, 18)
                .onAppear { focus = model.draft.number.isEmpty ? .number : .last }
                Spacer(minLength: 8)
                if !model.message.isEmpty {
                    ViewThatFits(in: .vertical) {
                        message
                        ScrollView { message }
                    }.frame(maxHeight: 66, alignment: .bottomLeading).padding(.horizontal, 24)
                }
            }
            HStack(spacing: 12) {
                if model.busy {
                    ProgressView().controlSize(.small)
                    Text(model.verification == nil ? "正在查询…" : "等待验证…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { model.cancel() }.keyboardShortcut(.cancelAction)
                if model.busy && model.verification == nil {
                    Button("查看官网验证") { model.showVerification() }
                } else if model.verification == nil {
                    Button("查询") { model.submit() }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                        .disabled(!model.draft.valid || model.busy)
                }
            }.controlSize(.large).padding(.horizontal, 24).padding(.vertical, 15)
        }.frame(width: model.contentSize.width, height: model.contentSize.height)
            .tint(rose)
    }
}
