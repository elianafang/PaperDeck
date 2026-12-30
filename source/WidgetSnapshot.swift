import Foundation

// This is the complete data contract with the read-only WidgetKit extension.
// Summary mode omits the optional preview. Never share account data, URLs or raw errors.
struct WidgetSnapshot: Codable, Equatable {
    // Retain the installed medium detail card’s identifier across the local upgrade.
    static let detailKind = "PaperDeckSubmissionSummary"
    static let overviewKind = "PaperDeckCounts"

    enum Placement {
        case noneInstalled, overview, details
        init(kinds: [String]) {
            if kinds.contains(WidgetSnapshot.detailKind) { self = .details }
            else if kinds.contains(WidgetSnapshot.overviewKind) { self = .overview }
            else { self = .noneInstalled }
        }
    }

    let pending, accepted, conferences, journals: Int
    let lastUpdate: Date?
    let needsAttention: Bool
    var total: Int { conferences + journals }

    struct ElsevierProgress: Codable, Equatable {
        let updated, completed, accepted, invited: String?
    }

    struct Row: Codable, Equatable {
        var title, venue, number, status: String
        let accepted, conference: Bool
        let rating, assessment: String?
        // Optional for snapshots written by the previous build.
        var source: String?
        var submitted: String?
        var roles: [String]?
        var schedule: String?
        var zone: String?
        var venueCount: Int?
        var sourceCount: Int?
        var retained: Bool?
        var elsevier: ElsevierProgress?
        var reviewVersion: String?

        var platform: String { source ?? (conference ? "OpenReview" : "期刊") }
        var hasScores: Bool { rating != nil || assessment != nil }
    }
    struct Preview: Codable, Equatable {
        static let capacity = 5
        let rows: [Row]
        var manual: Bool? = nil
        // Count the complete, unfiltered list before choosing up to five preview rows.
        // Optional so an extension can still read an older host's snapshot.
        var listCount: Int? = nil
    }
    var preview: Preview? = nil

    var detailCount: Int { preview?.listCount ?? total }

    static var location: URL? {
        // The extension's Application Support points into its own container.
        // Its sandbox grants read access only to the dedicated summary folder.
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithFileSystemRepresentation: home, isDirectory: true, relativeTo: nil)
            .appendingPathComponent("Library/Application Support/PaperDeck-Widget", isDirectory: true)
            .appendingPathComponent("summary.json")
    }

    static func load(from url: URL? = location) -> Self? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    @discardableResult
    static func publish(_ summary: Self?, at url: URL? = location) throws -> Bool {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let files = FileManager.default
        guard let summary else {
            guard files.fileExists(atPath: url.path) else { return false }
            try files.removeItem(at: url)
            return true
        }
        // Compare the canonical payload so upgrading also removes obsolete fields.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(summary)
        guard (try? Data(contentsOf: url)) != data else { return false }
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        return true
    }
}
