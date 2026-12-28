import AppKit
import Combine

@MainActor
final class Updater: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle, checking, available(String), waiting(String), installing(String), failed(String)

        var label: String {
            switch self {
            case .idle: return "检查更新"
            case .checking: return "检查中…"
            case .available(let v): return "更新 " + v
            case .waiting: return "待更新"
            case .installing: return "安装中…"
            case .failed: return "重试更新"
            }
        }
        var busy: Bool {
            switch self {
            case .checking, .installing: return true
            default: return false
            }
        }
        var delay: TimeInterval {
            switch self {
            case .waiting: return 60
            case .failed: return 15 * 60
            case .available: return 12 * 3600 // “稍后” keeps the badge without an hourly popup.
            default: return 12 * 3600
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var automatic = (UserDefaults.standard.object(forKey:"installUpdates") as? Bool) ?? true
    private weak var automaticItem: NSMenuItem?
    var installing: Bool {
        if case .installing = phase { return true }
        return false
    }
    var help: String {
        let prefix = "PaperDeck v" + version + " · "
        switch phase {
        case .waiting(let v): return prefix + "发现 " + v + "，投稿刷新结束后重试"
        case .failed(let detail): return prefix + detail + "，点击重试"
        case .installing(let v): return prefix + "正在安装 " + v
        default: return prefix + phase.label
        }
    }
    private var timer: Timer?
    private var checking = false
    private let defaults = UserDefaults.standard
    private let current = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private weak var checkItem: NSMenuItem?
    private let option = "installUpdates"
    private var ready: () -> Bool = { true }

    func add(to menu: NSMenu, whenIdle: @escaping () -> Bool) {
        ready = whenIdle
        NotificationCenter.default.addObserver(self, selector:#selector(choiceChanged(_:)),
            name:Notification.Name("PaperDeck.installChoice"),object:nil)
        checkItem = menu.addItem(withTitle: "检查更新…  v" + version, action: #selector(manual), keyEquivalent: "")
        checkItem?.target = self
        let item = menu.addItem(withTitle: "自动安装更新", action: #selector(toggle), keyEquivalent: "")
        item.target = self
        item.state = automatic ? .on : .off
        automaticItem = item
    }

    func start() {
        if wake == nil {
            wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification, object:nil, queue:.main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let deadline=self.nextCheck, Date() >= deadline else {return}
                    self.check(manual:false)
                }
            }
        }
        check(manual:false)
    }
    private var wake: NSObjectProtocol?
    private var nextCheck: Date?

    private func schedule() {
        timer?.invalidate()
        nextCheck = Date().addingTimeInterval(phase.delay)
        timer = Timer.scheduledTimer(withTimeInterval: phase.delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.start() }
        }
    }

    @objc private func choiceChanged(_ note:Notification) {
        let enabled=defaults.object(forKey:option) as? Bool ?? true
        if enabled != automatic { toggle() }
    }
    @objc func toggle() {
        automatic.toggle()
        defaults.set(automatic, forKey: option)
        automaticItem?.state = automatic ? .on : .off
        if automatic { start() }
    }

    @objc func manual() { check(manual: true) }

    static func updateNotesView(_ items: [String]) -> NSView {
        let width: CGFloat = 318
        let heading = NSTextField(labelWithString: "本次更新")
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.addArrangedSubview(heading)
        for item in items {
            let row = NSStackView()
            row.alignment = .firstBaseline
            row.spacing = 7
            let dot = NSTextField(labelWithString: "•")
            dot.textColor = .systemPink
            dot.font = .systemFont(ofSize: 14, weight: .bold)
            let label = NSTextField(wrappingLabelWithString: item)
            label.font = .systemFont(ofSize: 13)
            label.preferredMaxLayoutWidth = width - 20
            label.widthAnchor.constraint(equalToConstant: width - 20).isActive = true
            row.addArrangedSubview(dot)
            row.addArrangedSubview(label)
            stack.addArrangedSubview(row)
        }
        stack.setFrameSize(NSSize(width: width, height: stack.fittingSize.height))
        return stack
    }

    private func message(_ title: String, _ detail: String, install: Bool = false, notes: [String] = []) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        if !notes.isEmpty { alert.accessoryView = Self.updateNotesView(notes) }
        alert.addButton(withTitle: install ? "安装并重启" : "好")
        if install { alert.addButton(withTitle: "稍后") }
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
    private func fetch(_ url: URL, limit: Int) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data,response) = try await session.data(for: request)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200, data.count <= limit
        else { throw URLError(.badServerResponse) }
        return data
    }
    private func check(manual: Bool) {
        guard !checking else { return }
        checking = true
        timer?.invalidate()
        phase = .checking
        checkItem?.title = "正在检查更新…"
        Task {
            defer {
                checking = false
                checkItem?.title = "检查更新…  v" + version
                schedule()
            }
            do {
                let data = try await fetch(Release.website.appendingPathComponent("releases/latest.json"), limit: 16384)
                let release = try Release.verified(data)
                guard release.build > current else {
                    phase = .idle
                    if manual { _ = message("PaperDeck 已是最新版本", "当前版本 " + version, notes: release.build == current && release.version == version ? release.highlights : []) }
                    return
                }
                guard ready(), NSApp.modalWindow == nil else {
                    phase = .waiting(release.version)
                    if manual { _ = message("发现 PaperDeck " + release.version, "正在刷新投稿或设置组件，将在一分钟后自动重试。") }
                    return
                }
                if manual || !automatic {
                    phase = .available(release.version)
                    guard message("PaperDeck " + release.version + " 可用", "将验证更新签名和文件完整性，安装 Mac 测试版并重启。此版本尚未通过 Apple 公证。已保存的投稿和设置会保留。", install: true, notes: release.highlights) else { return }
                }
                let unattended = !manual && automatic
                phase = .installing(release.version)
                checkItem?.title = "正在安装 " + release.version + "…"
                let archive = try await fetch(release.archive, limit: release.bytes)
                try release.verify(archive)
                if unattended && !automatic { phase = .available(release.version); return }
                guard ready(), NSApp.modalWindow == nil else {
                    phase = .waiting(release.version)
                    return
                }
                let dest = Bundle.main.bundleURL.standardizedFileURL
                let personal = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/PaperDeck.app")
                let shared = dest.path == "/Applications/PaperDeck.app"
                guard shared || dest.path == personal.path else {
                    phase = .failed("请从应用程序目录运行")
                    if manual { _ = message("请从应用程序目录运行", "请将 PaperDeck.app 移入“应用程序”后重新打开。") }
                    return
                }
                try await Task.detached(priority: .utility) { try Self.install(archive, shared:shared) }.value
                let p = Process()
                p.executableURL = URL(fileURLWithPath:"/bin/zsh")
                p.arguments = ["-f","-c","while kill -0 $1 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "paperdeck", String(ProcessInfo.processInfo.processIdentifier), dest.path]
                try p.run()
                NSApp.terminate(nil)
            } catch {
                let shouldAlert = manual
                phase = .failed(error.localizedDescription)
                if shouldAlert {
                    _ = message("更新未完成", "请检查网络和应用程序目录的写入权限。若校验失败，请勿手动执行未验证的更新。\n" + error.localizedDescription)
                }
            }
        }
    }
    nonisolated static func install(_ archive: Data, shared: Bool = false) throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("PaperDeck-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        try archive.write(to: temp.appendingPathComponent("update.zip"))
        for (path,args) in [("/usr/bin/unzip",["-q","update.zip"]),("/bin/zsh",["-f","PaperDeck/install.sh",shared ? "--system" : "--no-launch"])] {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:path)
            task.currentDirectoryURL = temp
            task.arguments = args
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus != 0 { throw CocoaError(.executableLoad) }
        }
    }
}
