import SwiftUI
import CryptoKit

enum SubmissionRemoval {
    case temporary, permanent
}

@MainActor protocol SubmissionRemoving: AnyObject {
    // Resolve against the current record, never an index in a stale context menu.
    func removeSubmission(_ id: String, mode: SubmissionRemoval) throws -> Bool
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

    func block(_ id: String) {
        defaults.set(Array(saved.union([digest(id)])), forKey: Self.key)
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
