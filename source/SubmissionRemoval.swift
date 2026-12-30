import SwiftUI
import CryptoKit

enum SubmissionRemoval {
    case temporary, permanent
}

@MainActor protocol SubmissionRemoving: AnyObject {
    // Resolve against the current record, never an index in a stale context menu.
    func removeSubmissions(_ ids: Set<String>, mode: SubmissionRemoval) throws -> Set<String>
}

extension SubmissionRemoving {
    func removeSubmission(_ id: String, mode: SubmissionRemoval) throws -> Bool {
        try removeSubmissions([id], mode: mode).contains(id)
    }
}

// Store only fingerprints of portal-scoped identifiers. This also keeps provisional
// IDs (which can contain a title) out of the removal preferences.
struct SubmissionBlocks {
    static let key = "permanentlyRemovedSubmissions.v1"
    private let defaults: UserDefaults
    private var saved: Set<String> { Set(defaults.stringArray(forKey: Self.key) ?? []) }

    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func digest(_ id: String) -> String {
        Data(SHA256.hash(data: Data(id.utf8))).base64EncodedString()
    }

    func block(_ id: String) { block([id]) }

    func block(_ ids: Set<String>) {
        defaults.set(Array(saved.union(ids.map(digest))), forKey: Self.key)
    }

    func contains(_ id: String) -> Bool { saved.contains(digest(id)) }

    func keeping(_ papers: [Paper], in venue: Venue) -> [Paper] {
        let ids = saved
        guard !ids.isEmpty else { return papers }
        return papers.filter { !ids.contains(digest(venue.attemptID($0))) }
    }

    func keeping(_ papers: [IEEEManuscript], replacing previous: [IEEEManuscript]? = nil) -> [IEEEManuscript] {
        let ids = saved
        guard !ids.isEmpty else { return papers }
        // Only a newly returned row can be the assigned number of a blocked
        // provisional manuscript. An existing same-title record is never a match.
        let known = previous.map { Set($0.map(\.removalID)) }
        var matches = [String: [Int]]()
        var suppressed = Set<Int>()
        for (i, paper) in papers.enumerated() {
            if ids.contains(digest(paper.removalID)) {
                suppressed.insert(i)
            } else if let known, !known.contains(paper.removalID), paper.source != "IEEE",
                      !paper.number.hasPrefix("pending:"), paper.retained != true {
                var pending = paper
                pending.number = "pending:" + paper.title
                let alias = digest(pending.removalID)
                if ids.contains(alias) { matches[alias, default: []].append(i) }
            }
        }
        // Once a provisional record gets a unique number, bind the rule to that
        // number. Do not indefinitely suppress future resubmissions with the same title.
        var updated = ids
        for (alias, rows) in matches where rows.count == 1 {
            let i = rows[0]
            suppressed.insert(i)
            updated.remove(alias)
            updated.insert(digest(papers[i].removalID))
        }
        if updated != ids { defaults.set(Array(updated), forKey: Self.key) }
        return papers.enumerated().compactMap { suppressed.contains($0.offset) ? nil : $0.element }
    }
}

extension IEEEManuscript {
    var removalID: String {
        // After a cache deletion originalNumber is no longer returned by the site.
        var record = self
        record.originalNumber = nil
        if source == "IEEE" {
            record.number = number.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }
        return record.attemptID
    }
}

extension ElsevierPaper {
    // One tracked manuscript can move through several revisions.
    var removalID: String { "elsevier:" + seriesID }
}

typealias RemoveSubmission = @MainActor (String, SubmissionRemoval) throws -> Void
private enum RemoveSubmissionKey: EnvironmentKey {
    static let defaultValue: RemoveSubmission? = nil
}
extension EnvironmentValues {
    var removeSubmission: RemoveSubmission? {
        get { self[RemoveSubmissionKey.self] }
        set { self[RemoveSubmissionKey.self] = newValue }
    }
}

typealias CleanHistory = @MainActor (Set<String>) -> Void
private enum CleanHistoryKey: EnvironmentKey {
    static let defaultValue: CleanHistory? = nil
}
extension EnvironmentValues {
    var cleanHistory: CleanHistory? {
        get { self[CleanHistoryKey.self] }
        set { self[CleanHistoryKey.self] = newValue }
    }
}

@MainActor
enum SubmissionCleanup {
    typealias Item = SubmissionIndex.HistoryItem

    static func index(_ deck: AccountDeck, _ tracker: ElsevierStore) -> SubmissionIndex {
        let venues = deck.review.combined().venues
        let journals = (deck.ieee.combined()?.manuscripts ?? []) + (deck.springer.combined()?.manuscripts ?? []) + deck.publishers.papers
        return SubmissionIndex(venues:venues, ieee:journals, elsevier:tracker.papers,
            choices:UserDefaults.standard.dictionary(forKey:SubmissionIndex.choiceKey) as? [String:String] ?? [:])
    }

    static func candidates(_ index: SubmissionIndex, _ deck: AccountDeck, scope: Set<String>?) -> [Item] {
        // A shared record may have newer information in another account.
        // Do not let stale rejected/withdrawn copies remove a live submission.
        var protected = Set<String>()
        for store in deck.conferenceStores {
            for v in store.snapshot.venues {
                for p in v.papers ?? [] where p.status == .pending || p.status == .accepted {
                    protected.insert(v.attemptID(p))
                }
            }
        }
        for store in [deck.ieee,deck.springer] + deck.publishers.stores + deck.journals {
            for p in store.snapshot?.manuscripts ?? [] where p.category == .pending || p.category == .accepted {
                protected.insert(p.attemptID)
            }
        }
        var seen = Set<String>()
        return index.historyItems.filter {
            (scope?.contains($0.id) ?? true) && ($0.transferred || !protected.contains($0.id)) && seen.insert($0.id).inserted
        }
    }

    static func verify(_ chosen: [Item], current: [Item]) throws -> Set<String> {
        guard !chosen.isEmpty, Set(chosen).isSubset(of:Set(current)) else {
            throw SubmissionReadError("稿件列表已变化，请重新打开清理窗口核对。")
        }
        return Set(chosen.map(\.id))
    }

    private struct Preview: View {
        let items: [Item]
        @State var selected: Set<String>
        let changed: (Set<String>) -> Void
        var body: some View {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text("已选 \(selected.count) / \(items.count) 篇").fontWeight(.semibold)
                    Spacer()
                    Button("仅拒稿和撤稿") { selected = Set(items.filter(\.closed).map(\.id)) }
                    Button(selected.count == items.count ? "全不选" : "全选") {
                        selected = selected.count == items.count ? [] : Set(items.map(\.id))
                    }
                }.controlSize(.small)
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(items) { item in
                            Toggle(isOn:Binding(get:{ selected.contains(item.id) },set:{ checked in
                                if checked { selected.insert(item.id) } else { selected.remove(item.id) }
                            })) {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(verbatim:item.title).lineLimit(2).help(item.title)
                                    Text(verbatim:item.reference + " · " + item.reason)
                                        .font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.toggleStyle(.checkbox).padding(.vertical,7)
                            Divider()
                        }
                    }.padding(.horizontal,9)
                }.background(.quaternary.opacity(0.5), in:RoundedRectangle(cornerRadius:8))
                Text("临时删除后，再次同步或导入时可恢复。永久删除后，本机将跳过这些稿件。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.tint(.pink).onChange(of:selected) { _, value in changed(value) }
        }
    }

    static func prompt(_ items:[Item], scoped:Bool) -> ([Item],SubmissionRemoval)? {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = items.isEmpty ? "暂无可清理的无效稿件" : "清理无效稿件"
        if items.isEmpty {
            alert.informativeText = "当前没有可清理的划线历史记录。"
            alert.addButton(withTitle:"好")
            alert.runModal()
            return nil
        }
        let scope = scoped ? "当前列表" : "本机所有账号"
        alert.informativeText = "已选中\(scope)的划线历史稿件，包括转投前的旧稿。可取消勾选要保留的记录。不会更改官网投稿。"
        var ids = Set(items.map(\.id))
        let cancel = alert.addButton(withTitle:"取消")
        cancel.keyEquivalent = "\u{1b}"
        let temporary = alert.addButton(withTitle:"临时删除")
        let permanent = alert.addButton(withTitle:"永久删除…")
        temporary.isEnabled = !ids.isEmpty
        permanent.isEnabled = !ids.isEmpty
        permanent.hasDestructiveAction = true
        let view = NSHostingView(rootView:Preview(items:items,selected:ids) { [weak temporary,weak permanent] value in
            ids = value
            temporary?.isEnabled = !value.isEmpty
            permanent?.isEnabled = !value.isEmpty
        })
        view.frame = NSRect(x:0,y:0,width:390,height:CGFloat(min(items.count,4)*60+105))
        alert.accessoryView = view
        let result = alert.runModal()
        let chosen = items.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return nil }
        if result == .alertSecondButtonReturn { return (chosen,.temporary) }
        guard result == .alertThirdButtonReturn else { return nil }
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "永久删除这 \(chosen.count) 篇稿件？"
        confirm.informativeText = "本机以后刷新或导入备份时都不会重新添加这些稿件。此操作无法撤销，不会更改官网投稿。"
        confirm.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
        confirm.addButton(withTitle:"确认永久删除").hasDestructiveAction = true
        guard confirm.runModal() == .alertSecondButtonReturn else { return nil }
        return (chosen,.permanent)
    }
}

struct SubmissionRemovalMenu: View {
    @Environment(\.removeSubmission) private var remove
    let id: String
    let reference: String
    var manual = false

    var body: some View {
        if let remove {
            Button { perform(.temporary, remove) } label: {
                Label(manual ? "临时删除（可重新查询）" : "临时删除（下次同步时恢复）",
                      systemImage: "minus.circle")
            }
            Button(role: .destructive) { perform(.permanent, remove) } label: {
                Label("永久删除，不再添加…", systemImage: "trash")
            }
        }
    }

    private func perform(_ mode: SubmissionRemoval, _ action: @escaping RemoveSubmission) {
        DispatchQueue.main.async {
            if mode == .permanent {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "永久删除这条稿件？"
                alert.informativeText = reference + "\n\n本机 PaperDeck 将移除这条记录，以后刷新或重新导入都不会再添加。投稿网站上的稿件不受影响。"
                alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
                alert.addButton(withTitle: "永久删除").hasDestructiveAction = true
                NSApp.activate(ignoringOtherApps: true)
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            do { try action(id, mode) }
            catch {
                let alert = NSAlert()
                alert.messageText = "未删除稿件"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}
