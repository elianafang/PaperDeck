import AppKit
import SwiftUI
import Combine
import WidgetKit

enum PaperStatus: String, Codable {
    case pending, accepted, withdrawn, rejected, deskRejected

    var label: String {
        switch self {
        case .pending: return "待定"
        case .accepted: return "录用"
        case .withdrawn: return "撤稿"
        case .rejected: return "拒稿"
        case .deskRejected: return "直接拒稿"
        }
    }
}

enum AuthorRole: String, Codable {
    case first, second, corresponding, last

    var marker: String {
        switch self {
        case .first: return "🔴"
        case .second: return "🟡"
        case .corresponding, .last: return "🟢"
        }
    }

    var label: String {
        switch self {
        case .first: return "第一作者"
        case .second: return "第二作者"
        case .corresponding: return "通讯作者"
        case .last: return "尾作者"
        }
    }

    static var trackedNames: String {
        UserDefaults.standard.string(forKey:"authorNames") ?? ""
    }

    static var secondAuthors: String {
        let defaults=UserDefaults.standard
        guard let privateRule=defaults.string(forKey:"legacyCorrespondenceRule"),
              let owner=defaults.string(forKey:"legacyCorrespondenceOwner"),
              !owner.isEmpty, !aliases(owner).isDisjoint(with:aliases(trackedNames))
        else {return ""}
        return privateRule
    }

    // Allow both surname-first and given-name-first spellings for two-part names.
    static func ruleNames(_ list: String) -> Set<String> {
        var names = aliases(list)
        for item in list.components(separatedBy: CharacterSet(charactersIn:",，;；")) {
            let parts = item.split(whereSeparator: { $0.isWhitespace })
            if parts.count == 2 { names.insert(normalizedName(parts.reversed().joined())) }
        }
        names.remove("")
        return names
    }

    static func aliases(_ names: String) -> Set<String> {
        Set(names.components(separatedBy: CharacterSet(charactersIn:",，;；"))
            .map(normalizedName).filter { !$0.isEmpty })
    }

    static func matches(_ name: String) -> Bool {
        aliases(trackedNames).contains(normalizedName(name))
    }

    static func resolve(in authors: [String]?, complete: Bool = true, confirmedCorresponding: Bool?,
                        previous: [AuthorRole] = [], previouslyInferred: Bool = false)
        -> (roles: [AuthorRole], inferred: Bool) {
        let knownAuthors = authors.flatMap { $0.isEmpty ? nil : $0 }
        var roles = knownAuthors.map { positions(in: $0, complete: complete) }
            ?? previous.filter { $0 != .corresponding }
        let confirmed = confirmedCorresponding ?? (previous.contains(.corresponding) && !previouslyInferred)
        let inferred = !confirmed && knownAuthors.map { names in
            names.count > 1 && ruleNames(secondAuthors).contains(normalizedName(names[1])) &&
                names.contains(where: matches)
        } == true
        if confirmed || inferred { roles.append(.corresponding) }
        return (roles, inferred)
    }

    private static func normalizedName(_ name: String) -> String {
        name.lowercased().filter(\.isLetter)
    }

    private static func positions(in authors: [String], complete: Bool) -> [AuthorRole] {
        var roles: [AuthorRole] = []
        if let first = authors.first, matches(first) { roles.append(.first) }
        if authors.count > 1, matches(authors[1]) { roles.append(.second) }
        if complete, let last = authors.last, matches(last) { roles.append(.last) }
        return roles
    }
}

// Previous snapshots contained only a role, without the names it was derived from.
struct AuthorByline: Codable {
    var names: [String]?
    var corresponding: [String]?
    var complete: Bool
    var assignment: (roles: [AuthorRole], inferred: Bool) {
        AuthorRole.resolve(in:names, complete:complete,
                           confirmedCorresponding:corresponding?.contains(where: AuthorRole.matches))
    }
}

protocol TrackedSubmission {
    var byline: AuthorByline? { get set }
    var authorRoles: [AuthorRole]? { get set }
    var correspondingFromRule: Bool? { get set }
}
extension TrackedSubmission {
    mutating func reassign() {
        if let byline {
            let result = byline.assignment
            authorRoles = result.roles
            correspondingFromRule = result.inferred ? true : nil
        } else if UserDefaults.standard.bool(forKey:"authorIdentityChanged") {
            authorRoles = nil
            correspondingFromRule = nil
        } else if correspondingFromRule == true {
            // A migrated label without its byline is only evidence for its original rule.
            let old = UserDefaults.standard.string(forKey:"legacyCorrespondenceRule") ?? ""
            if old.isEmpty || AuthorRole.ruleNames(old) != AuthorRole.ruleNames(AuthorRole.secondAuthors) {
                authorRoles?.removeAll { $0 == .corresponding }
                correspondingFromRule = nil
            }
        }
    }
}

struct Paper: Codable, TrackedSubmission {
    var byline: AuthorByline? = nil
    let number, title: String
    let status: PaperStatus
    let reviews: Int?
    let averageRating: String?
    var overallAssessments: [String]? = nil
    var authorRoles: [AuthorRole]? = nil
    var correspondingFromRule: Bool? = nil
    var submittedAt: Double? = nil  // Unix seconds, when supplied by the portal
}

struct SubmissionCounts {
    var pending = 0
    var accepted = 0
    var withdrawn = 0
    var rejected = 0
    var other = 0

    var total: Int { pending + accepted + withdrawn + rejected + other }

    static func from(_ statuses: [PaperStatus?]) -> Self {
        var counts = Self()
        for status in statuses {
            switch status {
            case .pending: counts.pending += 1
            case .accepted: counts.accepted += 1
            case .withdrawn: counts.withdrawn += 1
            case .rejected, .deskRejected: counts.rejected += 1
            case nil: counts.other += 1
            }
        }
        return counts
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(pending: lhs.pending + rhs.pending, accepted: lhs.accepted + rhs.accepted,
             withdrawn: lhs.withdrawn + rhs.withdrawn, rejected: lhs.rejected + rhs.rejected,
             other: lhs.other + rhs.other)
    }
}

struct Venue: Codable {
    let name, detail, console: String
    let pending, withdrawn, rejected: Int
    var accepted: Int? = nil
    var papers: [Paper]? = nil
    var statistics: SubmissionCounts {
        if let papers { return .from(papers.map { Optional($0.status) }) }
        return SubmissionCounts(pending: pending, accepted: accepted ?? 0, withdrawn: withdrawn, rejected: rejected)
    }
    var count: Int { statistics.total }
    var displayName: String {
        name.replacingOccurrences(of: "TheWebConf ", with: "WWW ", options: [.anchored, .caseInsensitive])
    }
    var isARR: Bool { console.hasPrefix("aclweb.org/ACL/ARR/") }
    // https://aclrollingreview.org/reviewform#overall-assessment
    var ratingMaximum: Int? {
        if isARR { return 5 }
        if console == "ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors" { return 10 }
        return nil
    }
    // https://aclrollingreview.org/acguidelines#meta-review-form
    var overallAssessmentMaximum: Int? { isARR ? 5 : nil }
    var isCMT: Bool { console.hasPrefix("cmt:") }
    var platform: String { isCMT ? "CMT" : "OpenReview" }
    var url: URL {
        if isCMT { return CMTConsole.url(String(console.dropFirst(4))) ?? CMTConsole.home }
        var page = URLComponents(string: "https://openreview.net/group")!
        page.queryItems = [URLQueryItem(name: "id", value: console)]
        return page.url!
    }
}

struct Snapshot: Codable {
    let date: String
    var venues: [Venue]
}

let accent = Color(red: 1, green: 0.65, blue: 0.78)
final class PaperPanelSizing: ObservableObject {
    @Published var selectedRole: AuthorRole?
    private var authorObserver: NSObjectProtocol?
    init() {
        authorObserver = NotificationCenter.default.addObserver(forName:Notification.Name("PaperDeck.trackedNameChanged"),
            object:nil, queue:.main) { [weak self] _ in self?.selectedRole = nil }
    }
    deinit { if let authorObserver { NotificationCenter.default.removeObserver(authorObserver) } }
    @Published var manual = UserDefaults.standard.bool(forKey: "manualPaperWidgetSize") {
        didSet { UserDefaults.standard.set(manual, forKey: "manualPaperWidgetSize") }
    }
}

final class PaperWidget: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var scaleObserver:AnyCancellable?
    private var readingScale:CGFloat {CGFloat(min(150,max(80,(UserDefaults.standard.object(forKey:"paperTextScale") as? Int) ?? 100)))/100}
    private var defaultWidth: CGFloat {ceil(392*readingScale)}
    private var minimumWidth: CGFloat {ceil(330*readingScale)}
    private let minimumManualHeight: CGFloat = 140
    private let frameName = "PaperDeckWidget"
    private var initialVisibleFrame: NSRect?
    private let sizing = PaperPanelSizing()
    private var conferenceStore: PaperStore?
    private var journalStore: IEEEStore?
    private var springerStore: IEEEStore?
    @MainActor private lazy var publishers = PublisherStores()
    private var elsevierStore: ElsevierStore?
    var window: NSWindow!
    var tray: NSStatusItem!
    private var widgetChanges: AnyCancellable?
    private var importedSubmission: AnyCancellable?
    private var widgetSettingsRequested = false
    private var widgetDetailsRequested = false
    private var widgetSelectionRequested = false
    private var widgetReportedCount: Int?
    @MainActor private lazy var widgetList = WidgetPaperList()
    private var widgetErrorShown = false
    private var desktopMenu: NSMenuItem!
    private var desktopShown: Bool {
        get { UserDefaults.standard.object(forKey: "showDesktopWidget") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showDesktopWidget") }
    }
    private var gallery: WidgetSnapshot.Placement?
    private var checkingGallery = false
    private var checkedWidgetUpgrade = false

    @MainActor private func observeWidgets(_ review: PaperStore, _ ieee: IEEEStore,
                                           _ springer: IEEEStore, _ tracker: ElsevierStore) {
        let choices = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String:String] ?? [:] }
            .removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        let clock = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.string(forKey: ConferenceClock.key) ?? "" }
            .removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        let picks = widgetList.$selection.dropFirst().removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        let authors = NotificationCenter.default.publisher(for: Notification.Name("PaperDeck.trackedNameChanged"))
            .map { _ in () }.eraseToAnyPublisher()
        widgetChanges = Publishers.MergeMany([review.objectWillChange.eraseToAnyPublisher(),
            ieee.objectWillChange.eraseToAnyPublisher(), springer.objectWillChange.eraseToAnyPublisher(),
            tracker.objectWillChange.eraseToAnyPublisher(), publishers.objectWillChange.eraseToAnyPublisher(), choices, clock, authors, picks])
            .debounce(for: .milliseconds(350), scheduler: DispatchQueue.main)
            .sink { [weak self] in
                self?.publishWidget()
            }
        updateDesktop()
        checkGallery()
    }

    // WidgetKit owns placements. Query at launch, on activation and on the existing
    // wake/minute timer, even when automatic submission refresh has been disabled.
    @MainActor private func checkGallery() {
        guard !checkingGallery else { return }
        checkingGallery = true
        Task { @MainActor [self] in
            defer { checkingGallery = false }
            guard let widgets = try? await WidgetCenter.shared.currentConfigurations() else { return }
            let placement = WidgetSnapshot.Placement(kinds: widgets.map(\.kind))
            guard placement != gallery else { return }
            var retired = false
            if placement != .noneInstalled && !checkedWidgetUpgrade {
                checkedWidgetUpgrade = true
                retired = await Task.detached(priority: .utility) {
                    WidgetUpgrade.retireDisplaced()
                }.value
            }
            gallery = placement
            // Publish from the current stores, even if the saved counts did not change.
            publishWidget(placementChanged: true)
            if retired {
                // Allow extension registration to settle. Do not poll or fetch submissions.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, self.gallery == placement else { return }
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if tray != nil { checkGallery() }
    }

    @MainActor private func publishWidget(placementChanged: Bool = false, openedDetails: Bool = false, reportedCount: Int? = nil) {
        guard let review=conferenceStore, let ieee=journalStore, let springer=springerStore, let tracker=elsevierStore else { return }
        var summary: WidgetSnapshot?
        if gallery == .overview || gallery == .details || widgetList.isVisible {
            let journals = (ieee.combined()?.manuscripts ?? []) + (springer.combined()?.manuscripts ?? []) + publishers.papers
            let index = SubmissionIndex(venues: review.combined().venues, ieee: journals,
                elsevier: tracker.papers,
                choices: UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String:String] ?? [:])
            let latest = [SubmissionUpdateTime.formatter.date(from: review.combined().date),
                          ieee.combined()?.date, springer.combined()?.date, tracker.updatedAt, publishers.stores.compactMap { $0.snapshot?.date }.max()].compactMap { $0 }.max()
            let issue = journals.contains { $0.retained == true } || ([review.status, ieee.status, springer.status, tracker.status] + publishers.stores.map(\.status) + (AccountDeck.current?.extraStatuses ?? [])).contains { status in
                switch status { case .partial, .failed: return true; default: return false }
            }
            summary = WidgetSnapshot(pending: index.totals.pending, accepted: index.totals.accepted,
                conferences: index.conferenceTotals.total, journals: index.totals.total - index.conferenceTotals.total,
                lastUpdate: latest, needsAttention: issue)
            if gallery == .details || widgetList.isVisible {
                let papers = WidgetPapers(index, venues: review.combined().venues, journals: journals, trackers: tracker.papers)
                if gallery == .details { summary?.preview = papers.preview(selection: widgetList.selection) }
                if widgetList.notes != papers.notes { widgetList.notes = papers.notes }
                if widgetList.items != papers.items { widgetList.items = papers.items }
            }
        }
        if !widgetList.isVisible && gallery != .details { widgetList.clear() }
        guard let gallery else { return }
        do {
            let changed = try WidgetSnapshot.publish(gallery == .noneInstalled ? nil : summary)
            // WidgetKit may still be displaying an earlier timeline even when the
            // on-disk snapshot is current. Repair on placement or a stale card tap.
            if changed || (placementChanged && gallery != .noneInstalled) {
                WidgetCenter.shared.reloadAllTimelines()
            } else if openedDetails && gallery == .details && reportedCount != summary?.detailCount {
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.detailKind)
            }
            widgetErrorShown = false
        } catch {
            guard !widgetErrorShown else { return }
            widgetErrorShown = true
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "通知中心统计更新失败"
                alert.informativeText = "请检查本机存储空间和权限。通知中心可能暂时显示旧统计。"
                alert.runModal()
            }
        }
    }

    @MainActor private func updateDesktop() {
        desktopMenu.title = desktopShown ? "隐藏桌面小组件" : "显示桌面小组件"
        if desktopShown {
            if !visiblePanel.isVisible { visiblePanel.orderFrontRegardless() }
        } else {
            visiblePanel.orderOut(nil)
        }
    }

    @MainActor private lazy var updates = Updater()
    private var submissionTimer:Timer?
    // A login item may start while the screen is still locked. Do not open a
    // login window or read the device key until the desktop is available.
    @MainActor private func afterUnlock(_ operation:@escaping @MainActor ()->Void) {
        if MacAutoLogin.unlocked { operation(); return }
        Task {
            while !MacAutoLogin.unlocked || Preferences.editingSecrets || NSApp.modalWindow != nil {
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            }
            operation()
        }
    }
    @MainActor private func scheduleRefreshes() {
        let timer=Timer(timeInterval:60,target:self,selector:#selector(checkSubmissions(_:)),
                        userInfo:nil,repeats:true)
        timer.tolerance=5
        RunLoop.main.add(timer,forMode:.common)
        submissionTimer=timer
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(resumed(_:)),
            name:NSWorkspace.didWakeNotification,object:nil)
    }
    @MainActor @objc private func checkSubmissions(_ timer:Timer) { checkGallery(); refreshIfDue() }
    @MainActor @objc private func resumed(_ note:Notification) { checkGallery(); refreshIfDue() }
    @MainActor private func refreshIfDue() {
        guard SubmissionClock.enabled(), !updates.installing, !Preferences.editingSecrets,
              NSApp.modalWindow == nil, MacAutoLogin.unlocked else {return}
        AccountDeck.current?.refresh(.hourly)
        elsevierStore?.refresh(automatic:true)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Editing.install()
        SubmissionAlerts.shared.start()
        let prefs=UserDefaults.standard
        if prefs.string(forKey:"legacyCorrespondenceRule") != nil,
           prefs.string(forKey:"legacyCorrespondenceOwner") == nil, !AuthorRole.trackedNames.isEmpty {
            prefs.set(AuthorRole.trackedNames,forKey:"legacyCorrespondenceOwner")
        }
        let snapshot = Snapshot(date: "尚未同步", venues: [])
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: defaultWidth, height: 232),
                          styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "PaperDeck"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: minimumWidth, height: 70)
        var previousScale=readingScale
        scaleObserver=NotificationCenter.default.publisher(for:UserDefaults.didChangeNotification).receive(on:RunLoop.main).sink { [weak self] _ in
            guard let self, previousScale != self.readingScale else {return}
            let ratio=self.readingScale/previousScale
            previousScale=self.readingScale
            self.window.minSize=NSSize(width:self.minimumWidth,height:70)
            let frame=self.window.frame
            self.applySize(NSSize(width:max(self.minimumWidth,self.sizing.manual ? frame.width:self.defaultWidth),height:self.sizing.manual ? frame.height:ceil(frame.height*ratio)))
            if let mini=self.miniWindow {
                let f=mini.frame
                self.placeMini(mini,NSSize(width:ceil(f.width*ratio),height:ceil(f.height*ratio)),at:NSPoint(x:f.minX,y:f.maxY))
            }
        }
        window.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        let conferences = PaperStore(seed: snapshot)
        let journals = IEEEStore()
        let springer = IEEEStore(portal:.springer)
        springerStore=springer
        let deck=AccountDeck(conferences,journals,springer,publishers)
        AccountDeck.current=deck
        Preferences.additionalBusy={AccountDeck.current?.busy == true || AccountDeck.current?.publishers.busy == true}
        let elsevier = ElsevierStore()
        conferenceStore = conferences
        journalStore = journals
        elsevierStore = elsevier
        importedSubmission = elsevier.didImport.sink { [weak self] _ in
            guard let self, desktopShown else { return }
            maximizePanel()
        }
        let stores: [any SubmissionRemoving] = [conferences, deck.cmt, journals, springer, elsevier] + publishers.stores
        let remove: RemoveSubmission = { [weak self] id, mode in
            var removed=false
            for store in stores + (AccountDeck.current?.extras ?? []) {
                guard try store.removeSubmission(id, mode: mode) else { continue }
                removed=true
            }
            if removed {
                if mode == .permanent { self?.widgetList.forget(id) }
                self?.publishWidget()
                return
            }
            throw SubmissionReadError("稿件列表已更新，请重新选择。")
        }
        widgetList.removeSubmission = remove
        let host = NSHostingView(rootView: PaperPanel(
            store: conferences, ieee: journals, springer: springer, publishers: publishers, elsevier: elsevier, sizing: sizing, updates: updates,
            onHeightChange: { [weak self] height in if let self { self.fitHeight(ceil(height*self.readingScale)) } },
            onResize: { [weak self] size in self?.dragResize(to: size) },
            onResizeEnd: { [weak self] in self?.saveSize() },
            minimize: { [weak self] in self?.minimizePanel() }
        ).environment(\.removeSubmission, remove)
         .environment(\.cleanHistory, { [weak self] ids in self?.showCleanup(scope:ids) })
         .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "https" else { return .discarded }
            NSWorkspace.shared.open(url)
            return .handled
        }).modifier(ReadingScale()).ignoresSafeArea())
        host.sizingOptions = []
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // Restore before enabling autosave, so a new frame never overwrites a saved position.
        let restored = window.setFrameUsingName(frameName)
        window.setFrameAutosaveName(frameName)
        if !restored { initialVisibleFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame }
        if sizing.manual {
            applySize(window.frame.size)
        } else {
            fitHeight(232)
        }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if UserDefaults.standard.bool(forKey: "compactPaperTable") {
            minimizePanel(restoring: true)
        }
        tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let icon = NSApp.applicationIconImage?.copy() as? NSImage {
            icon.size = NSSize(width: 18, height: 18)
            icon.accessibilityDescription = window.title
            tray.button?.image = icon
        }
        tray.button?.toolTip = window.title
        let menu = NSMenu()
        desktopMenu = menu.addItem(withTitle: "", action: #selector(toggle), keyEquivalent: "")
        desktopMenu.target = self
        menu.addItem(withTitle: "恢复自动大小", action: #selector(restoreAutomaticSize), keyEquivalent: "").target = self
        menu.addItem(withTitle: "导出跨端投稿备份…", action: #selector(exportRecords), keyEquivalent: "").target = self
        menu.addItem(withTitle: "清理无效稿件…", action: #selector(cleanHistory), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(platformMenuItem())
        menu.addItem(withTitle: "首选项…", action: #selector(setup), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "刷新会议和期刊", action: #selector(refreshSubmissions), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "PaperDeck 官网", action: #selector(website), keyEquivalent: "").target = self
        updates.add(to: menu) { [publishers] in AccountDeck.current?.busy != true && AccountDeck.current?.visibleLogin != true && !publishers.busy && !publishers.stores.contains(where:\.login.visible) && !Preferences.blocksUpdate && !FeedbackPanel.inUse && !conferences.refreshing && !journals.refreshing && !conferences.login.visible && !journals.login.visible && !springer.login.visible && !springer.refreshing && !elsevier.busy }
        menu.addItem(ChangeLogWindow.shared.menuItem())
        menu.addItem(withTitle: "帮助", action: #selector(paperDeckHelp), keyEquivalent: "").target = self
        menu.addItem(withTitle: "反馈…", action: #selector(paperDeckFeedback), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 PaperDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        tray.menu = menu
        observeWidgets(conferences, journals, springer, elsevier)
        DispatchQueue.main.async {
            self.updates.start()
            self.scheduleRefreshes()
            if CommandLine.arguments.contains("--restore-auto-login") {
                self.afterUnlock { Preferences.repairLogin(conferences,journals,springer,migrate:true) }
            } else if self.widgetDetailsRequested {
                self.openWidgetDetails(choose: self.widgetSelectionRequested, reportedCount: self.widgetReportedCount)
            } else if self.widgetSettingsRequested || CommandLine.arguments.contains("--preferences") || !UserDefaults.standard.bool(forKey: "accountSetup12") {
                self.setup()
            } else if !CommandLine.arguments.contains(where: { $0.hasPrefix("--refresh-") }) {
                self.afterUnlock { AccountDeck.current?.refresh(.startup) }
            }
            // SwiftUI can report several heights before the initial table settles.
            if self.initialVisibleFrame != nil {
                host.layoutSubtreeIfNeeded()
                self.applySize(self.window.frame.size)
                self.initialVisibleFrame = nil
                self.saveSize()
            }
        }
        if CommandLine.arguments.contains("--refresh-ieee") {
            afterUnlock { journals.refresh() }
        } else if CommandLine.arguments.contains("--refresh-cmt") {
            let retry = CommandLine.arguments.contains("--retry-paused-cmt")
            afterUnlock {
                let store = deck.cmt
                store.refresh(quiet:true, retryPaused:retry)
                // Report this one run only. Never print page text, URLs, account or paper identifiers.
                Task { @MainActor in
                    do {
                        while store.refreshing { try await Task.sleep(for:.milliseconds(200)) }
                    } catch { return }
                    let outcome:String
                    switch store.status {
                    case .succeeded: outcome = "success"
                    case .partial: outcome = "partial"
                    case .failed(let reason):
                        if store.login.limited { outcome = "limited" }
                        else if store.login.needsLoginRepair { outcome = "credentials-unavailable" }
                        else if reason.contains("拒绝登录") { outcome = "refused" }
                        else if reason.contains("安全验证") { outcome = "verification" }
                        else if reason.contains("登录表单") { outcome = "form" }
                        else if reason.contains("作者列表") { outcome = "list" }
                        else { outcome = "unavailable" }
                    default: outcome = "cancelled"
                    }
                    let summary = "CMT result=\(outcome) attempted=\(store.login.attempted) visible=\(store.login.visible)\n"
                    FileHandle.standardError.write(Data(summary.utf8))
                }
            }
        } else if CommandLine.arguments.contains("--refresh-conferences") {
            conferences.refresh()
        } else if CommandLine.arguments.contains("--refresh-springer") {
            afterUnlock { springer.refresh(quiet:true) }
        } else if CommandLine.arguments.contains("--refresh-now") {
            refreshSubmissions()
        }
    }
    @MainActor @objc private func website() { NSWorkspace.shared.open(Release.website) }

    // Keep the table mounted and its autosaved frame independent of the borderless overview.
    private var miniWindow: NSWindow?
    private var visiblePanel: NSWindow { miniWindow ?? window }

    @MainActor private func minimizePanel(restoring: Bool = false) {
        guard miniWindow == nil, let conferenceStore, let journalStore, let springerStore, let elsevierStore else { return }
        let overview = MiniPaperPanel(store: conferenceStore, ieee: journalStore, springer: springerStore, publishers: publishers, elsevier: elsevierStore,
                                      sizing: sizing, updates: updates,
                                      resize: { [weak self] size in
                                          guard let self, let panel = self.miniWindow else { return }
                                          self.placeMini(panel, self.scaled(size), at: NSPoint(x: panel.frame.minX, y: panel.frame.maxY))
                                      },
                                      restore: { [weak self] in self?.maximizePanel() })
        let miniSize = scaled(overview.initialSize)
        let mini = NSWindow(contentRect: NSRect(origin: .zero, size: miniSize),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        mini.isOpaque = false
        mini.backgroundColor = .clear
        mini.hasShadow = false
        mini.isReleasedWhenClosed = false
        mini.isMovableByWindowBackground = true
        mini.collectionBehavior = window.collectionBehavior
        mini.level = window.level
        mini.title = window.title + " · 缩略总览"
        let host = NSHostingView(rootView: overview.modifier(ReadingScale()))
        host.sizingOptions = []
        mini.contentView = host
        let miniFrame = frameName + "Overview"
        let previous = restoring && mini.setFrameUsingName(miniFrame)
        let topLeft = previous ? NSPoint(x: mini.frame.minX, y: mini.frame.maxY)
                               : NSPoint(x: window.frame.minX, y: window.frame.maxY)
        mini.setFrameAutosaveName(miniFrame)
        placeMini(mini, miniSize, at: topLeft)
        miniWindow = mini
        UserDefaults.standard.set(true, forKey: "compactPaperTable")
        window.orderOut(nil)
        if desktopShown { mini.orderFrontRegardless() }
    }

    @MainActor private func placeMini(_ panel: NSWindow, _ size: NSSize, at anchor: NSPoint) {
        var frame = NSRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.x + 1, y: anchor.y - 1)) }
        if let area = (screen ?? window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
            frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        }
        panel.setFrame(frame, display: true)
    }

    @MainActor private func maximizePanel() {
        guard let mini = miniWindow else { return }
        let anchor = NSPoint(x: mini.frame.minX, y: mini.frame.maxY)
        mini.orderOut(nil)
        mini.setFrameAutosaveName("")
        miniWindow = nil
        UserDefaults.standard.set(false, forKey: "compactPaperTable")
        window.setFrameTopLeftPoint(anchor)
        applySize(window.frame.size)
        if desktopShown { window.orderFrontRegardless() }
        saveSize()
    }

    private func scaled(_ s:NSSize)->NSSize { NSSize(width:ceil(s.width*readingScale),height:ceil(s.height*readingScale)) }
    private func fitHeight(_ height: CGFloat) {
        guard !sizing.manual, height > 0 else { return }
        applySize(NSSize(width: defaultWidth, height: height))
    }

    private func dragResize(to size: NSSize) {
        initialVisibleFrame = nil
        if !sizing.manual { sizing.manual = true }
        let old = window.frame
        let visible = window.screen?.visibleFrame
        let width = min(size.width, visible.map { $0.maxX - old.minX } ?? size.width)
        let height = min(size.height, visible.map { old.maxY - $0.minY } ?? size.height)
        applySize(NSSize(width: max(minimumWidth, width), height: max(minimumManualHeight, height)))
    }

    private func applySize(_ size: NSSize) {
        let old = window.frame
        var frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if let screen = initialVisibleFrame ?? window.screen?.visibleFrame {
            frame.size.width = min(frame.width, screen.width)
            frame.size.height = min(frame.height, screen.height)
            if initialVisibleFrame != nil {
                frame.origin.x = (screen.midX - frame.width / 2).rounded()
                frame.origin.y = (screen.midY - frame.height / 2).rounded()
            }
            frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
            frame.origin.y = max(screen.minY, min(frame.minY, screen.maxY - frame.height))
        }
        if frame != old { window.setFrame(frame, display: true) }
    }

    private func saveSize() { window.saveFrame(usingName: frameName) }

    func windowWillMove(_ notification: Notification) { initialVisibleFrame = nil }

    func windowWillStartLiveResize(_ notification: Notification) {
        initialVisibleFrame = nil
        sizing.manual = true
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard sizing.manual else { return frameSize }
        return NSSize(width: max(minimumWidth, frameSize.width),
                      height: max(minimumManualHeight, frameSize.height))
    }

    func windowDidEndLiveResize(_ notification: Notification) { saveSize() }

    @objc private func restoreAutomaticSize() {
        sizing.manual = false
        fitHeight(window.frame.height)
    }

    @MainActor @objc private func paperDeckHelp() {
        NSWorkspace.shared.open(URL(string: "https://paperdeck-mac.vercel.app/#questions")!)
    }
    @MainActor @objc private func paperDeckFeedback() {
        FeedbackPanel.show()
    }
    @MainActor func platformMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "投稿平台", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: PanelConnections.symbol, accessibilityDescription: nil)
        let submenu = NSMenu(title: item.title)
        for (title, action) in [
            ("打开 OpenReview", #selector(openConference)),
            ("打开 CMT", #selector(openCMT)),
            ("打开 IEEE", #selector(openJournal)),
            ("打开 Springer Nature", #selector(openSpringer)),
            ("打开 Taylor & Francis", #selector(openTaylor)),
            ("打开 Wiley", #selector(openWiley)),
            ("打开 Frontiers", #selector(openFrontiers)),
            ("打开 BMJ（稿号或 ORCID）", #selector(openBMJ)),
            ("ScholarOne（选择期刊）…", #selector(openScholarOne)),
            ("添加 Elsevier 投稿…", #selector(addElsevierSubmission))
        ] {
            submenu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        item.submenu = submenu
        return item
    }

    @MainActor @objc private func openCMT() { AccountDeck.current?.open(.cmt) }
    @MainActor @objc private func openConference() { conferenceStore?.connect() }
    @MainActor @objc private func cleanHistory() { showCleanup(scope:nil) }

    @MainActor private func showCleanup(scope:Set<String>?) {
        guard let deck = AccountDeck.current, let tracker = elsevierStore else { return }
        let preview = SubmissionCleanup.candidates(SubmissionCleanup.index(deck,tracker),deck,scope:scope)
        guard let (chosen,mode) = SubmissionCleanup.prompt(preview,scoped:scope != nil) else { return }
        let current = SubmissionCleanup.index(deck,tracker)
        var removed = Set<String>()
        defer {
            for (group,id) in current.survivingChoices(afterRemoving:removed) {
                TransferChoices.shared.choose(id,for:group)
            }
            if mode == .permanent { for id in removed { widgetList.forget(id) } }
            if !removed.isEmpty { publishWidget() }
        }
        do {
            guard !deck.busy, !deck.review.refreshing, !deck.ieee.refreshing, !deck.springer.refreshing,
                  !publishers.busy, !tracker.busy else {
                throw SubmissionReadError("正在刷新或查询投稿，请稍后再试。")
            }
            let ids = try SubmissionCleanup.verify(chosen, current:SubmissionCleanup.candidates(current,deck,scope:scope))
            var stores: [any SubmissionRemoving] = deck.conferenceStores
            stores += [deck.ieee,deck.springer] + publishers.stores + deck.journals
            stores.append(tracker)
            for store in stores {
                removed.formUnion(try store.removeSubmissions(ids, mode:mode))
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = removed.isEmpty ? "未清理稿件" : "清理未完成，已处理 \(removed.count) 篇"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @MainActor @objc private func exportRecords() {
        NSApp.activate(ignoringOtherApps:true)
        PortableExport.save(venues:conferenceStore?.combined().venues ?? [],
                            journals:(journalStore?.combined()?.manuscripts ?? []) + (springerStore?.combined()?.manuscripts ?? []) + publishers.papers,
                            trackers:elsevierStore?.papers ?? [])
    }

    @MainActor @objc private func setup() {
        guard let conferenceStore,let journalStore,let springerStore else { return }
        Preferences.show(conferenceStore,journalStore,springerStore) { [weak self] in
            let choices=UserDefaults.standard.dictionary(forKey:SubmissionIndex.choiceKey) as? [String:String] ?? [:]
            return SubmissionIndex(venues:conferenceStore.combined().venues,
                                   ieee:(journalStore.combined()?.manuscripts ?? []) + (springerStore.combined()?.manuscripts ?? []) + (self?.publishers.papers ?? []),
                                   elsevier:self?.elsevierStore?.papers ?? [],choices:choices).checklist
        }
    }
    @MainActor @objc private func openTaylor() { publishers.open("taylor") }
    @MainActor @objc private func openScholarOne() { publishers.open("scholarone") }
    @MainActor @objc private func openBMJ() { publishers.open("bmj") }
    @MainActor @objc private func openFrontiers() { publishers.open("frontiers") }
    @MainActor @objc private func openWiley() { publishers.open("wiley") }
    @MainActor @objc private func openSpringer() { springerStore?.connect() }
    @MainActor @objc private func openJournal() { journalStore?.connect() }
    @MainActor @objc private func refreshSubmissions() {
        if case .installing = updates.phase { return }
        guard let conferenceStore,let journalStore,let springerStore,let elsevierStore else {return}
        let connections=PanelConnections(review:conferenceStore,ieee:journalStore,springer:springerStore,tracker:elsevierStore,publishers:publishers)
        if connections.canRefresh { connections.refresh() } else { setup() }
    }

    @MainActor @objc private func addElsevierSubmission() { elsevierStore?.addSubmission() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if desktopShown { visiblePanel.orderFrontRegardless() } else { setup() }
        return false
    }
    @MainActor private func openWidgetDetails(choose: Bool = false, reportedCount: Int? = nil) {
        widgetList.show()
        publishWidget(openedDetails: !choose, reportedCount: reportedCount)
        if choose { widgetList.beginChoosing() }
        checkGallery()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let choose = urls.contains { $0.absoluteString == "paperdeck://widget-selection" }
        let details = urls.first { $0.scheme == "paperdeck" && $0.host == "submissions" && $0.path.isEmpty }
        if choose || details != nil {
            let reportedCount = details.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                .queryItems?.first(where: { $0.name == "count" })?.value.flatMap { Int($0) }
            if tray == nil {
                widgetDetailsRequested = true
                widgetSelectionRequested = choose
                widgetReportedCount = reportedCount
            } else { openWidgetDetails(choose: choose, reportedCount: reportedCount) }
        } else if urls.contains(where: { $0.absoluteString == "paperdeck://settings" }) {
            if tray == nil { widgetSettingsRequested = true } else { setup() }
        }
    }

    @MainActor @objc func toggle() {
        desktopShown.toggle()
        updateDesktop()
    }
}

let app = NSApplication.shared
let delegate = PaperWidget()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
