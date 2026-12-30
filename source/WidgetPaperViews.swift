import SwiftUI

enum PaperInk {
    static let base = Color(red:0.098, green:0.082, blue:0.102)
    static let header = Color(red:0.13, green:0.095, blue:0.125)
    static let rule = Color(red:0.27, green:0.20, blue:0.25)
    static let muted = Color(red:0.78, green:0.73, blue:0.77)
    static let sky = Color(red:0.61, green:0.84, blue:1)
    static let rose = Color(red:1, green:0.56, blue:0.73)
    static let amber = Color(red:1, green:0.855, blue:0.52)
    static let mint = Color(red:0.49, green:0.906, blue:0.694)
}

// Preserve recency within each group, including journals from different publications.
struct PaperSection: Identifiable {
    typealias Row = WidgetSnapshot.Row
    struct Group: Identifiable {
        let id: String
        let rows: [Row]
    }
    let id: String
    let conference: Bool
    let groups: [Group]
    var count: Int { groups.reduce(0) { $0 + $1.rows.count } }

    static func make(_ rows: [Row]) -> [PaperSection] {
        let platforms = Dictionary(grouping: rows, by: \.platform)
        var order = [String]()
        for row in rows where !order.contains(row.platform) { order.append(row.platform) }
        return order.sorted { platforms[$0]?.first?.conference == true && platforms[$1]?.first?.conference == false }
            .compactMap { name in
                guard let entries = platforms[name], let first = entries.first else { return nil }
                let sorted = Dictionary(grouping: entries, by: { first.conference ? $0.venue : name })
                var seen = Set<String>()
                let groups = entries.compactMap { row -> Group? in
                    let key = first.conference ? row.venue : name
                    guard seen.insert(key).inserted, let items = sorted[key] else { return nil }
                    return Group(id: key, rows: items)
                }
                return PaperSection(id: name, conference: first.conference, groups: groups)
            }
    }
}

struct PaperGroupLabel: View {
    let name: String
    let subtitle: String?
    let count: Int
    let platform: Bool
    var collapsed: Bool? = nil
    var compact = false

    var body: some View {
        HStack(spacing: 6) {
            if let collapsed {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .bold)).frame(width: 12).foregroundStyle(PaperInk.muted)
            }
            Text(verbatim: name).font(.system(size: compact ? 12 : 13, weight: .bold)).layoutPriority(1)
            if let subtitle {
                Text(verbatim: subtitle).font(.system(size: (compact ? 10 : 11) + (platform ? 1 : 0), weight: .medium))
                    .foregroundStyle(PaperInk.muted)
            }
            Spacer(minLength: 0)
            Text("\(count) 篇").font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(PaperInk.muted).fixedSize()
        }.lineLimit(1).minimumScaleFactor(0.84).contentShape(Rectangle())
    }
}

// Shared by the main table and the full list reached from Notification Center.
struct ElsevierProgressView: View {
    let submitted: String?
    let progress: WidgetSnapshot.ElsevierProgress

    private func metric(_ label:String, _ value:String?, _ color:Color) -> some View {
        VStack(spacing:2) {
            Text(label).font(.caption2).foregroundStyle(PaperInk.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            Text(verbatim:value ?? "—").font(.callout.bold().monospacedDigit())
                .foregroundStyle(value == nil ? PaperInk.muted : color)
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            let sent = Text("提交日期 \(submitted ?? "—")")
            let updated = Text("更新时间 \(progress.updated ?? "—")")
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { sent; updated }.fixedSize()
                VStack(alignment:.leading,spacing:2) { sent; updated }
            }.font(.caption2.monospacedDigit()).foregroundStyle(PaperInk.muted)
            HStack(spacing:4) {
                metric("评审完成",progress.completed,PaperInk.mint)
                Divider().frame(height:23)
                metric("接受评审邀请",progress.accepted,PaperInk.sky)
                Divider().frame(height:23)
                metric("发出评审邀请",progress.invited,PaperInk.rose)
            }.padding(.vertical,6)
                .background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:7))
                .help("邀请数仅供参考，所需评审份数由期刊决定。横线表示官网未提供数据。")
        }
    }
}

struct PaperDetailRow: View {
    let row: WidgetSnapshot.Row
    var compact = false
    var inlineVenue = false
    private var stateColor: Color { row.retained == true ? PaperInk.muted : (row.accepted ? PaperInk.mint : PaperInk.amber) }
    private var metadata: String {
        let number = row.conference && row.number.hasPrefix("#") ? String(row.number.dropFirst()) : row.number
        return [inlineVenue ? row.venue : nil, number, row.elsevier != nil && !compact ? nil : row.submitted].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 5) {
            HStack(spacing: 4) {
                Text(verbatim: metadata).font(.system(size: compact ? 10 : 11, weight: .medium))
                    .foregroundStyle(PaperInk.muted).lineLimit(1).minimumScaleFactor(0.86)
                Spacer(minLength: 0)
                Text(row.retained == true ? "上次记录" : (row.accepted ? "录用" : "待定"))
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundStyle(stateColor).padding(.horizontal, 6).padding(.vertical, compact ? 1 : 2)
                    .background(stateColor.opacity(0.115), in: RoundedRectangle(cornerRadius: 5)).fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                let roles = row.roles ?? []
                if roles.contains("first") { marker(Color(red:1,green:0.4,blue:0.42), "第一作者") }
                if roles.contains("second") { marker(Color(red:1,green:0.82,blue:0.3), "第二作者") }
                if roles.contains("corresponding") || roles.contains("last") {
                    marker(Color(red:0.34,green:0.85,blue:0.55), "通讯作者或尾作者")
                }
                Text(verbatim: row.title).font(.system(size: compact ? 12 : 13, weight: .semibold))
                    .lineLimit(compact ? 1 : nil).fixedSize(horizontal: false, vertical: true)
            }
            if row.hasScores {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let rating = row.rating { score("Average Rating", rating, PaperInk.sky) }
                    if row.rating != nil && row.assessment != nil {
                        Rectangle().fill(PaperInk.rule).frame(width: 1, height: 12).padding(.horizontal, 3)
                            .alignmentGuide(.firstTextBaseline) { $0.height - 2 }
                    }
                    if let assessment = row.assessment { score("Overall Assessment", assessment, PaperInk.rose) }
                }.lineLimit(1).minimumScaleFactor(0.83)
            } else if let progress = row.elsevier {
                if compact {
                    let head = inlineVenue ? row.status : row.venue + " · " + row.status
                    let summary = "完成 \(progress.completed ?? "—") · 接受 \(progress.accepted ?? "—") · 邀请 \(progress.invited ?? "—")"
                    ViewThatFits(in:.horizontal) {
                        Text(verbatim:head + " · " + summary).fixedSize()
                        Text(verbatim:row.status + " · " + summary).lineLimit(1).minimumScaleFactor(0.85)
                    }.font(.system(size:10,weight:.medium)).foregroundStyle(PaperInk.muted)
                } else {
                    Text(verbatim:row.venue + " · " + row.status)
                        .font(.caption.weight(.medium)).foregroundStyle(PaperInk.muted)
                    if let version=row.reviewVersion {Text(verbatim:version).font(.caption2).foregroundStyle(PaperInk.rose)}
                    ElsevierProgressView(submitted:row.submitted,progress:progress)
                }
            } else if !row.conference {
                Text(verbatim: inlineVenue ? row.status : [row.venue, row.status].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: compact ? 10 : 11, weight: .medium)).foregroundStyle(PaperInk.muted)
                    .lineLimit(compact ? 1 : nil)
            }
        }.accessibilityElement(children: .combine)
    }

    private func marker(_ color: Color, _ label: String) -> some View {
        Circle().fill(color).frame(width: 7, height: 7).accessibilityLabel(label)
            .alignmentGuide(.firstTextBaseline) { $0.height + 1 }
    }

    @ViewBuilder private func score(_ label: String, _ value: String, _ color: Color) -> some View {
        Text(verbatim: label).foregroundStyle(PaperInk.muted).font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
        Text(verbatim: value).foregroundStyle(color).font(.system(size: compact ? 12 : 13, weight: .bold)).layoutPriority(1)
    }
}
