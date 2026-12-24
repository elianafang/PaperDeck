import Foundation

struct ConferenceSchedule {
    let rebuttal: String
    let notification: String
    let source: URL
    let note: String
    var alternateSource: URL? = nil
}

// Only conference dates use this clock. Portal timestamps keep their own timezone.
struct ConferenceClock {
    static let key = "conferenceTimeZone"
    static let defaultID = "AoE"
    static let common: [(id: String, label: String)] = [
        (defaultID, "AoE (UTC−12)"), ("system", "跟随系统"), ("UTC", "UTC"),
        ("Asia/Shanghai", "北京时间"), ("Asia/Tokyo", "东京"), ("Asia/Singapore", "新加坡"),
        ("Asia/Kolkata", "新德里"), ("Europe/London", "伦敦"), ("Europe/Paris", "巴黎"),
        ("America/New_York", "纽约"), ("America/Chicago", "芝加哥"),
        ("America/Los_Angeles", "洛杉矶"), ("Australia/Sydney", "悉尼")
    ]
    static let choices: [(id: String, label: String)] = {
        let pinned = Set(common.map(\.id))
        return common + TimeZone.knownTimeZoneIdentifiers.sorted().filter { !pinned.contains($0) }.map { ($0, $0) }
    }()
    static func normalized(_ id: String?) -> String {
        choices.first { $0.id == id }?.id ?? defaultID
    }

    private static let aoe = TimeZone(secondsFromGMT: -12 * 3600)!
    private static let aoeDate = formatter("yyyy-MM-dd", timeZone: aoe)
    private let full: DateFormatter
    private let short: DateFormatter
    let label: String

    init(_ preference: String = Self.defaultID, system: TimeZone = .current) {
        let id = Self.normalized(preference)
        let zone: TimeZone
        switch id {
        case Self.defaultID: zone = Self.aoe
        case "system": zone = system
        default: zone = TimeZone(identifier: id) ?? Self.aoe
        }
        label = id == "system" ? "系统 · \(zone.identifier)" : Self.common.first { $0.id == id }?.label ?? id
        full = Self.formatter("yyyy/MM/dd HH:mm", timeZone: zone)
        short = Self.formatter("MM/dd HH:mm", timeZone: zone)
    }

    func forConsole(_ console: String) -> ConferenceSchedule? {
        switch console {
        case "thecvf.com/CVPR/2027/Conference/Authors":
            return ConferenceSchedule(
                rebuttal: "\(openingDay("2027-01-25")) → \(instant("2027-02-01T20:00:00Z"))",
                notification: aoeWindow("2027-02-25"),
                source: URL(string: "https://cvpr.thecvf.com/Conferences/2027/Dates")!,
                note: "出分及开放日 \(aoeWindow("2027-01-25"))。表中截止时间取自官网倒计时。征稿页按 AoE 日末换算为 \(aoeDeadline("2027-02-01"))，请以投稿系统为准。最终通知仅公布日期。",
                alternateSource: URL(string: "https://cvpr.thecvf.com/Conferences/2027/CallForPapers")!
            )
        case "ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors":
            return ConferenceSchedule(
                rebuttal: "\(openingDay("2026-12-15")) → \(aoeDeadline("2026-12-20"))",
                notification: aoeWindow("2027-01-04"),
                source: URL(string: "https://www2027.thewebconf.org/research-track-papers/")!,
                note: "开放日 \(aoeWindow("2026-12-15"))。截止按 AoE 日末换算。最终通知仅公布日期。"
            )
        case "aclweb.org/ACL/ARR/2026/October/Authors":
            return ConferenceSchedule(
                rebuttal: "2026/11/24 – 11/30",
                notification: "2026/12/17 · 元评审",
                source: URL(string: "https://aclrollingreview.org/dates")!,
                note: "ARR 发布元评审，不代表会议最终录用。官网未注明时区，保留原日期。"
            )
        case "KDD.org/2027/Research_Track_Cycle_1/Authors":
            return ConferenceSchedule(
                rebuttal: "\(openingDay("2026-09-29")) → \(aoeDeadline("2026-10-13"))",
                notification: aoeWindow("2026-11-14"),
                source: URL(string: "https://kdd2027.kdd.org/research-track-call-for-papers/")!,
                note: "第一轮开放日 \(aoeWindow("2026-09-29"))。截止按 AoE 日末换算。最终通知仅公布日期。"
            )
        default: return nil
        }
    }

    private static let lastMinuteOfDay: TimeInterval = 24 * 60 * 60 - 60

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let result = DateFormatter()
        result.locale = Locale(identifier: "en_US_POSIX")
        result.timeZone = timeZone
        result.dateFormat = format
        return result
    }

    // An opening date alone does not imply a midnight opening time.
    private func openingDay(_ day: String) -> String {
        guard let start = Self.aoeDate.date(from: day) else { return day }
        let a = full.string(from: start).prefix(10)
        let b = full.string(from: start.addingTimeInterval(Self.lastMinuteOfDay)).prefix(10)
        return a == b ? String(a) : "\(a)–\(b.suffix(2))"
    }

    private func aoeWindow(_ day: String) -> String {
        guard let start = Self.aoeDate.date(from: day) else { return day + " AoE" }
        let end = start.addingTimeInterval(Self.lastMinuteOfDay)
        if full.timeZone == Self.aoe { return day.replacingOccurrences(of: "-", with: "/") }
        return "\(full.string(from: start)) – \(short.string(from: end))"
    }

    private func aoeDeadline(_ day: String) -> String {
        guard let start = Self.aoeDate.date(from: day) else { return day + " AoE" }
        return short.string(from: start.addingTimeInterval(Self.lastMinuteOfDay))
    }

    private func instant(_ timestamp: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: timestamp) else { return timestamp }
        return short.string(from: date)
    }
}
