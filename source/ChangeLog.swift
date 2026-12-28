import AppKit
import SwiftUI

// The most recent entry is also the short, signed summary for Check for Updates.
// Older entries stay in the app bundle. Reading them never fetches or installs an update.
struct ChangeLog: Decodable {
    struct Entry: Decodable, Identifiable {
        let version: String
        let date: String
        let title: String
        let notes: [String]
        let emphasizeLead: Bool?
        var id: String { version }
    }

    let entries: [Entry]
    private enum CodingKeys: String, CodingKey { case history }

    init(from decoder: Decoder) throws {
        let current = try Entry(from: decoder)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        entries = [current] + (try fields.decode([Entry].self, forKey: .history))
    }

    static func load(from bundle: Bundle = .main) throws -> ChangeLog {
        guard let url = bundle.url(forResource: "release-notes", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func matching(_ query: String) -> [Entry] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if terms.isEmpty { return entries }
        // A complete version selects that release, even if a later note mentions it.
        let versions = terms.filter { $0.range(of: #"^[vV]?[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil }
        let keywords = terms.filter { !versions.contains($0) }
        return entries.filter { item in
            guard versions.allSatisfy({ $0 == item.version || $0.lowercased() == "v" + item.version }) else { return false }
            let text = (["v" + item.version, item.date, item.title] + item.notes).joined(separator: " ")
            return keywords.allSatisfy { text.localizedStandardContains($0) }
        }
    }
}

@MainActor
final class ChangeLogWindow: NSObject, NSWindowDelegate {
    static let shared = ChangeLogWindow()
    static let menuTitle = "更新日志…"
    private var panel: NSPanel?

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: Self.menuTitle, action: #selector(show), keyEquivalent: "")
        item.target = self
        return item
    }

    @objc func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        guard let log = try? ChangeLog.load() else {
            let alert = NSAlert()
            alert.messageText = "无法读取更新日志"
            alert.informativeText = "可在 PaperDeck 的 GitHub 发布页查看历史版本。"
            alert.addButton(withTitle: "打开发布页")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "https://github.com/elianafang/PaperDeck/releases")!)
            }
            return
        }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 604, height: 618),
                            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = "PaperDeck · 更新日志"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let host = NSHostingView(rootView: ChangeLogView(log: log, installed: version))
        host.sizingOptions = []
        panel.contentView = host
        panel.contentMinSize = NSSize(width: 414, height: 320)
        if !panel.setFrameUsingName("PaperDeck.ChangeLog") { panel.center() }
        panel.setFrameAutosaveName("PaperDeck.ChangeLog")
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        panel = nil
    }
}

struct ChangeLogView: View {
    let log: ChangeLog
    let installed: String?
    @State private var search = ""
    @AppStorage("paperTextScale") private var fontPercent = 100
    @Environment(\.colorScheme) private var scheme
    private var scale: CGFloat { CGFloat(min(150, max(80, fontPercent))) / 100 }
    private var rose: Color {
        scheme == .dark ? Color(red: 1, green: 0.61, blue: 0.76) : Color(red: 0.70, green: 0.09, blue: 0.34)
    }

    var body: some View {
        let results = log.matching(search)
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 42, height: 42).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("PaperDeck").font(.system(size: 17, weight: .bold))
                    Text(search.isEmpty ? "共 \(results.count) 个版本" : "找到 \(results.count) 个版本")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }.fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索版本号或功能", text: $search)
                        .textFieldStyle(.plain).accessibilityLabel("搜索版本号或功能")
                        .onExitCommand {
                            if !search.isEmpty { search = "" } else { NSApp.keyWindow?.performClose(nil) }
                        }
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.buttonStyle(.plain).accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 10).frame(maxWidth: 238, minHeight: 31)
                .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
            }
            .padding(.horizontal, 19).padding(.vertical, 14)
            Divider()
            if results.isEmpty {
                ContentUnavailableView("没有匹配的版本", systemImage: "magnifyingglass",
                                       description: Text("试试其他版本号或关键词。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(results) { entry in
                            if entry.id != results.first?.id { Divider() }
                            row(entry)
                        }
                    }
                    .padding(.horizontal, 22)
                }
                .id(search)
                .textSelection(.enabled)
            }
        }
        .tint(rose)
    }

    private func row(_ item: ChangeLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Text("v" + item.version)
                    .font(.system(size: 13 * scale, weight: .bold)).monospacedDigit()
                    .foregroundStyle(rose)
                if item.version == installed {
                    Text("当前版本").font(.system(size: 11 * scale, weight: .medium))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .foregroundStyle(rose).background(rose.opacity(0.12), in: Capsule())
                }
                Spacer()
                Text(item.date).font(.system(size: 12 * scale)).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(item.title).font(.system(size: 16 * scale, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            bullets(item)
        }
        .padding(.vertical, 18)
    }

    private func bullets(_ item: ChangeLog.Entry) -> some View {
        ForEach(item.notes.indices, id: \.self) { index in
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text("•").foregroundStyle(rose).accessibilityHidden(true)
                noteText(item.notes[index], emphasizeLead: item.emphasizeLead == true)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 13 * scale))
        }
    }

    private func noteText(_ note: String, emphasizeLead: Bool) -> Text {
        guard emphasizeLead, let comma = note.firstIndex(of: "，") else { return Text(note) }
        return Text("\(Text(note[..<comma]).fontWeight(.semibold))\(note[comma...])")
    }
}
