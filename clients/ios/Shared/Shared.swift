import Foundation

// Widget links contain only fixed actions, never author names, titles or account data.
enum WidgetRoute: String, CaseIterable {
    case overview, settings, refresh, pending, accepted, first, second, corresponding, last
    static let roles: [WidgetRoute] = [.first, .second, .corresponding, .last]
    var url: URL { URL(string:"paperdeck://"+rawValue)! }

    init?(url:URL) {
        guard let action=Self.allCases.first(where: { $0.url.absoluteString == url.absoluteString }) else { return nil }
        self=action
    }
}

struct Digest: Codable, Equatable {
    var active = 0
    var pending = 0
    var accepted = 0
    var roles = [0,0,0,0]
    var venues = [String]()
    var updated = [String:Double]()
    var health = [String:String]()
    var fontPercent:Int?
    var textScale:CGFloat { CGFloat(min(150,max(80,fontPercent ?? 100))) / 100 }
    static let kind = "PaperDeckOverview"
    static let sources = ["OpenReview","IEEE","Elsevier","Springer Nature","Taylor & Francis","Wiley","Frontiers","BMJ"]
}
enum Shared {
    enum InboxError:Error {case full}
    static var folder: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey:"PaperDeckGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)
    }
    static var snapshot: Digest {
        guard let file = folder?.appendingPathComponent("overview.json"),
              let data = try? Data(contentsOf:file),
              let result = try? JSONDecoder().decode(Digest.self,from:data) else {return Digest()}
        return result
    }
    static func publish(_ value:Digest) throws {
        guard let directory = folder else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(value).write(to:directory.appendingPathComponent("overview.json"),
                                             options:[.atomic,.completeFileProtection])
    }
    static func incoming() -> [URL] {
        guard let directory = folder else {return []}
        return ((try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("incoming-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    static func validate(_ data: Data, source: String) throws -> Int {
        guard Digest.sources.contains(source), data.count < 8_000_000,
              let body = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let rows = body["rows"] as? [[String:Any]], rows.count <= 5000,
              rows.allSatisfy({ ($0["source"] as? String) == source && !(($0["title"] as? String) ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty })
              else { throw CocoaError(.fileReadCorruptFile) }
        return rows.count
    }
    static func enqueue(_ payload:String, source:String) throws -> Int {
        guard let directory = folder else { throw CocoaError(.fileNoSuchFile) }
        let count = try validate(Data(payload.utf8),source:source)
        guard count > 0 else {return 0}
        guard incoming().count < 32 else { throw InboxError.full }
        // Use sub-millisecond order for adjacent snapshots instead of sorting them by random UUID.
        let micros = Int64(Date().timeIntervalSince1970 * 1_000_000)
        var file = directory.appendingPathComponent("incoming-\(micros)-\(UUID()).json")
        let data = try JSONSerialization.data(withJSONObject:["source":source,"payload":payload,"time":Double(micros)/1000])
        try data.write(to:file,options:[.atomic,.completeFileProtection])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? file.setResourceValues(flags)
        return count
    }
}


#if os(iOS)
import SwiftUI

// Native screens follow the nearest Dynamic Type step relative to the
// system preference. Keep accessibility sizes under system control.
extension DynamicTypeSize {
    func paperDeckSize(_ scale:CGFloat)->DynamicTypeSize {
        let sizes:[DynamicTypeSize]=[.xSmall,.small,.medium,.large,.xLarge,.xxLarge,.xxxLarge]
        guard let index=sizes.firstIndex(of:self) else {return self}
        let offset=Int((((scale*100).rounded()-100)/10).rounded())
        return sizes[min(sizes.count-1,max(0,index+offset))]
    }
}
#endif
