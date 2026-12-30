import Foundation

// IDs identify attempts, not titles. In particular two venues can use the same paper number.
extension Venue {
    var identity:String { isCMT ? console.lowercased() : "or:" + console }
    func attemptID(_ paper: Paper) -> String { identity + ":" + paper.number }
}
extension IEEEManuscript {
    var attemptID: String {
        if source=="ScholarOne",let scholarSite {return "ScholarOne:"+scholarSite+":"+scholarBase}
        if source=="BMJ" {return "BMJ:"+number.lowercased()}
        let prefix = publisher.map { $0 + ":" + publication + ":" } ?? (springer == true ? "springer:" + publication + ":" : "ieee:")
        return prefix + (originalNumber ?? number)
    }
}
extension ElsevierPaper {
    var attemptID: String { "elsevier:" + publication + ":" + number }
}

struct SubmissionIndex {
    struct Decision {
        let group: String
        let current: String?
        let manual: Bool
        let estimated: Bool
        let currentLabel: String
    }

    struct HistoryItem: Identifiable, Hashable {
        let id, title, reference, reason: String
        let closed: Bool
        let transferred: Bool
    }
    private(set) var historyItems: [HistoryItem] = []

    private struct Attempt {
        let id: String
        let title: String
        let label: String
        let status: PaperStatus?
        let submitted: Double?
        var active: Bool { status == .pending || status == .accepted }
    }

    static let choiceKey = "paperTransferChoices"
    static let separate = "separate"
    private(set) var decisions: [String: Decision] = [:]
    private var closed: Set<String> = []
    private(set) var conferenceTotals = SubmissionCounts()
    private(set) var cmtTotals = SubmissionCounts()
    private(set) var openReviewTotals = SubmissionCounts()
    private var journalCounts: [String:SubmissionCounts] = [:]
    func journalTotals(_ source:String) -> SubmissionCounts { journalCounts[source] ?? SubmissionCounts() }
    var springerTotals: SubmissionCounts { journalTotals("Springer Nature") }
    var ieeeTotals: SubmissionCounts { journalTotals("IEEE") }
    private(set) var elsevierTotals = SubmissionCounts()
    private(set) var roles: [[AuthorRole]] = []
    // nil restores the complete list, including crossed-out submission history.
    private var matchingIDs: Set<String>?
    var filtering: Bool { matchingIDs != nil }
    func visible(_ id: String) -> Bool { matchingIDs?.contains(id) ?? true }
    private let edits=Correspondence.edits
    private(set) var checklist:[Correspondence.Item]=[]
    func resolved(_ id:String,_ values:[AuthorRole]?)->[AuthorRole] {
        Correspondence.resolve(values ?? [],override:edits[id])
    }
    private var counts: [String: SubmissionCounts] = [:]
    var totals: SubmissionCounts { journalCounts.values.reduce(conferenceTotals + elsevierTotals, +) }

    func excluded(_ id: String) -> Bool {
        if closed.contains(id) { return true }
        guard let current = decisions[id]?.current else { return false }
        return current != id
    }

    // A manual winner remains current after removing only some older attempts.
    // Keep the original decision too, in case temporarily deleted rows return.
    func survivingChoices(afterRemoving ids:Set<String>) -> [String:String] {
        var result = [String:String]()
        var seen = Set<String>()
        for id in ids {
            guard let decision = decisions[id], decision.manual, let winner = decision.current,
                  !ids.contains(winner), seen.insert(decision.group).inserted else { continue }
            let remaining = decision.group.components(separatedBy:"\u{1F}").filter { !ids.contains($0) }
            if remaining.count > 1 { result[remaining.joined(separator:"\u{1F}")] = winner }
        }
        return result
    }

    func statistics(_ venue: Venue) -> SubmissionCounts { counts[venue.console] ?? SubmissionCounts() }

    // Match complete titles only. Keep mathematical symbols, digits and accents significant.
    static func titleKey(_ title: String) -> String {
        let text = title.precomposedStringWithCompatibilityMapping.lowercased()
        let key = text.filter { $0.isLetter || $0.isNumber || $0.isSymbol || $0 == "#" }
        if ["", "untitled", "unknown", "na", "notavailable", "暂无标题", "无标题"].contains(key) { return "" }
        return key
    }

    init(venues: [Venue], ieee: [IEEEManuscript], elsevier: [ElsevierPaper],
         choices: [String: String] = [:], role: AuthorRole? = nil) {
        var attempts: [Attempt] = []
        var detected=Set<String>()
        for venue in venues {
            for paper in venue.papers ?? [] {
                if paper.authorRoles?.contains(.corresponding)==true {detected.insert(venue.attemptID(paper))}
                attempts.append(Attempt(id: venue.attemptID(paper), title: paper.title,
                                        label: venue.displayName + " #" + paper.number,
                                        status: paper.status, submitted: paper.submittedAt))
            }
        }
        for paper in ieee {
            if paper.authorRoles?.contains(.corresponding)==true {detected.insert(paper.attemptID)}
            attempts.append(Attempt(id: paper.attemptID, title: paper.title, label: paper.source + " · " + paper.publication + " · " + paper.displayNumber,
                                    status: paper.category, submitted: paper.submittedAt))
        }
        for paper in elsevier {
            if paper.authorRoles.contains(.corresponding) {detected.insert(paper.attemptID)}
            attempts.append(Attempt(id: paper.attemptID, title: paper.title, label: "Elsevier · " + paper.publication + " · " + paper.number,
                                    status: paper.category, submitted: paper.submissionDate?.timeIntervalSince1970))
        }

        // A closed attempt is history even if there is no matching resubmission.
        closed = Set(attempts.filter { !$0.active }.map(\.id))
        let groups = Dictionary(grouping: attempts.filter(\.active), by: { Self.titleKey($0.title) })
        for (key, group) in groups where !key.isEmpty && group.count > 1 {
            // Scope a manual correction to this set of attempts. Re-evaluate if a new attempt arrives.
            let groupID = group.map(\.id).sorted().joined(separator: "\u{1F}")
            let override = choices[groupID]
            let explicit = group.first { $0.id == override }
            let separate = override == Self.separate
            let days = group.compactMap { $0.submitted.map { floor($0 / 86400) } }
            let latest = days.count == group.count ? days.max() : nil
            let newest = group.filter { record in
                guard let latest, let stamp = record.submitted else { return false }
                return floor(stamp / 86400) == latest
            }
            // Missing dates or a tie: prefer a confirmed acceptance, otherwise the first displayed row.
            let candidates = newest.isEmpty ? group : newest
            let preferred = candidates.first { $0.status == .accepted } ?? candidates.first
            let current = separate ? nil : (explicit ?? preferred)
            let decision = Decision(group: groupID, current: current?.id, manual: separate || explicit != nil,
                                    estimated: newest.count != 1 && explicit == nil && !separate,
                                    currentLabel: current?.label ?? "")
            for record in group { decisions[record.id] = decision }
        }
        // Offer only records the dashboard has already marked as historical.
        // Match the stable attempt, never the title or a filtered row number.
        historyItems = attempts.compactMap { item in
            guard excluded(item.id) else { return nil }
            let terminal = item.status == .rejected || item.status == .deskRejected || item.status == .withdrawn
            let reason = terminal ? (item.status?.label ?? "历史") : "旧稿 · " + (item.status?.label ?? "已替换")
            return HistoryItem(id:item.id, title:item.title, reference:item.label, reason:reason, closed:terminal, transferred:item.active)
        }
        checklist = attempts.map { item in
            Correspondence.Item(id:item.id,title:item.title,detail:item.label,active:!excluded(item.id),
                                detected:detected.contains(item.id))
        }
        // Resolve transfers before applying the role. An older submission must
        // never reappear just because the newer submission has different authors.
        if role != nil { matchingIDs = [] }
        for venue in venues {
            let stats: SubmissionCounts
            if let papers = venue.papers {
                var values = [PaperStatus]()
                for paper in papers where include(venue.attemptID(paper), paper.authorRoles, role) {
                    values.append(paper.status)
                }
                stats = .from(values)
            } else {
                stats = role == nil ? SubmissionCounts(pending: venue.pending, accepted: venue.accepted ?? 0) : SubmissionCounts()
            }
            counts[venue.console] = stats
            conferenceTotals = conferenceTotals + stats
            if venue.isCMT { cmtTotals = cmtTotals + stats } else { openReviewTotals = openReviewTotals + stats }
        }
        var journalStates = [String:[PaperStatus?]]()
        for paper in ieee where include(paper.attemptID, paper.authorRoles, role) {
            journalStates[paper.source,default:[]].append(paper.category)
        }
        journalCounts = journalStates.mapValues { .from($0) }
        var trackedStates = [PaperStatus]()
        for paper in elsevier where include(paper.attemptID, paper.authorRoles, role) {
            trackedStates.append(paper.category)
        }
        elsevierTotals = .from(trackedStates)
    }

    private mutating func include(_ id: String, _ authorship: [AuthorRole]?, _ selected: AuthorRole?) -> Bool {
        guard !excluded(id) else { return false }
        // The other filter buttons keep showing counts for the entire active list.
        let effective=resolved(id,authorship)
        if authorship != nil || !effective.isEmpty { roles.append(effective) }
        guard let selected else { return true }
        guard effective.contains(selected) else { return false }
        matchingIDs?.insert(id)
        return true
    }
}
