import SwiftUI
import WidgetKit

struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: WidgetSnapshot?
}

struct SummaryProvider: TimelineProvider {
    let details: Bool

    func placeholder(in context: Context) -> SummaryEntry {
        sample()
    }

    func sample() -> SummaryEntry {
        let demo: [WidgetSnapshot.Row] = [
            .init(title:"Efficient Reasoning with Small Models", venue:"ACL ARR 2026.10", number:"#2718", status:"待定", accepted:false, conference:true, rating:"4.00/5", assessment:"4.5/5", source:"OpenReview", submitted:"2026-10-16", roles:["first"], schedule:"Rebuttal 11/24 – 11/30 | Notification 12/17 · 元评审", zone:"时区未注明", venueCount:2, sourceCount:7),
            .init(title:"A Closer Look at Multilingual Retrieval", venue:"ACL ARR 2026.10", number:"#3144", status:"待定", accepted:false, conference:true, rating:"3.67/5", assessment:"4/5", source:"OpenReview", submitted:"2026-10-14", roles:["second"], schedule:"Rebuttal 11/24 – 11/30 | Notification 12/17 · 元评审", zone:"时区未注明", venueCount:2, sourceCount:7),
            .init(title:"Fast Ranking for Dynamic Networks", venue:"WWW 2027", number:"#4032", status:"待定", accepted:false, conference:true, rating:"8.00/10", assessment:nil, source:"OpenReview", submitted:"2026-10-11", roles:["first"], schedule:"Rebuttal 12/15→12/20 23:59 | Notification 01/04", zone:"AoE (UTC−12)", venueCount:2, sourceCount:7),
            .init(title:"Graph Search with Adaptive Routing", venue:"WWW 2027", number:"#2716", status:"待定", accepted:false, conference:true, rating:"7.50/10", assessment:nil, source:"OpenReview", submitted:"2026-10-10", roles:["last"], schedule:"Rebuttal 12/15→12/20 23:59 | Notification 01/04", zone:"AoE (UTC−12)", venueCount:2, sourceCount:7)
        ]
        return SummaryEntry(date: .now, summary: .init(pending: 9, accepted: 3, conferences: 7, journals: 5,
                                               lastUpdate: .now, needsAttention: false, preview: details ? .init(rows:demo) : nil))
    }
    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    private func current() -> SummaryEntry {
        var value = WidgetSnapshot.load()
        // Never put titles in an overview timeline, even when both cards are present.
        if !details { value?.preview = nil }
        return .init(date: .now, summary: value)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let entry = current()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(15 * 60))))
    }
}

struct SummaryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SummaryEntry
    let details: Bool
    private var medium: Bool { family == .systemMedium }
    private var rose: Color { renderingMode == .fullColor ? Color(red:1,green:0.53,blue:0.71) : .primary }
    private var mint: Color { renderingMode == .fullColor ? Color(red:0.47,green:0.9,blue:0.72) : .primary }

    var body: some View {
        Group {
            if details, let value = entry.summary, let preview = value.preview {
                SubmissionCard(value: value, preview: preview, medium: medium)
                    .privacySensitive()
            } else if details {
                waiting.padding(16)
            } else {
                overview
            }
        }
        .widgetURL(URL(string: details && entry.summary != nil
            ? "paperdeck://submissions?count=\(entry.summary?.detailCount ?? 0)"
            : "paperdeck://submissions"))
        .lineLimit(1).monospacedDigit()
        .foregroundStyle(renderingMode == .fullColor ? Color.white : .primary)
        .containerBackground(for: .widget) {
            if details { PaperInk.base } else { CardBackground() }
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("PaperDeck").font(.headline)
            Spacer(minLength: 4)
            Text("正在等待投稿数据").font(.callout)
            Text("点按打开 PaperDeck").font(.caption).foregroundStyle(rose)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let url = Bundle.main.url(forResource: "icon", withExtension: "png"),
                   let logo = NSImage(contentsOf: url) {
                    Image(nsImage: logo).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                }
                Text("PaperDeck").font(.system(size: 14, weight: .bold))
                Spacer(minLength: 0)
                if family != .systemSmall { Text("投稿总览").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            if let value = entry.summary {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(value.total)").font(.system(size: 34, weight: .bold, design: .rounded))
                            Text("篇").font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            Text("在投 \(value.pending)").foregroundStyle(rose).widgetAccentable()
                            Text("录用 \(value.accepted)").foregroundStyle(mint)
                        }.font(.system(size: 12, weight: .semibold))
                    }
                    if family != .systemSmall {
                        Spacer()
                        VStack(spacing: 9) {
                            count("会议", value.conferences, value.total)
                            count("期刊", value.journals, value.total)
                        }.frame(maxWidth: 130)
                    }
                }.privacySensitive()
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    if value.needsAttention {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("部分未更新")
                    } else if let date = value.lastUpdate {
                        Text("最近更新")
                        Text(date, style: .relative)
                    } else {
                        Text("等待首次刷新")
                    }
                }.font(.system(size: 11)).foregroundStyle(.secondary).privacySensitive()
            } else {
                Text("点按打开 PaperDeck").font(.caption).foregroundStyle(rose)
            }
        }
        .minimumScaleFactor(0.75)
    }
    private func count(_ label: String, _ n: Int, _ total: Int) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text("\(n)").fontWeight(.bold)
            }.font(.system(size: 12))
            GeometryReader { proxy in
                Capsule().fill(.secondary.opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule().fill(rose).frame(width: proxy.size.width * CGFloat(n) / CGFloat(max(total,1)))
                    }
            }.frame(height: 4)
        }
    }
}

struct CardBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(red:0.18,green:0.1,blue:0.15), Color(red:0.065,green:0.05,blue:0.07)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct SubmissionCard: View {
    let value: WidgetSnapshot
    let preview: WidgetSnapshot.Preview
    let medium: Bool

    private func rowHeight(_ row: WidgetSnapshot.Row) -> CGFloat {
        row.conference && !row.hasScores ? 39 : 53
    }

    // Budget complete headers and rows together. Never leave an orphan conference at the bottom.
    private func sections(in height: CGFloat) -> (sections: [PaperSection], extra: CGFloat) {
        var remaining = height - 29
        var selected = [WidgetSnapshot.Row]()
        for row in preview.rows.prefix(WidgetSnapshot.Preview.capacity) {
            var cost = rowHeight(row)
            if !selected.contains(where: { $0.platform == row.platform }) { cost += 26 }
            if row.conference && !selected.contains(where: { $0.venue == row.venue }) {
                cost += row.schedule == nil ? 23 : 35
            }
            if cost > remaining { continue }
            remaining -= cost
            selected.append(row)
        }
        return (PaperSection.make(selected), min(16, max(0, remaining) / CGFloat(max(1, selected.count))))
    }

    // Keep the chosen order even if grouping would move a journal or hide a pick.
    private func needsInlineRows(_ sections: [PaperSection]) -> Bool {
        guard preview.manual == true else { return false }
        return sections.flatMap(\.groups).flatMap(\.rows) != preview.rows
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let layout = sections(in: size.height)
            VStack(alignment: .leading, spacing: 0) {
                if preview.rows.isEmpty {
                    Spacer()
                    Text(preview.manual == true ? "所选稿件暂不可用，请重新选稿" : (value.total > 0 ? "请在 PaperDeck 刷新以获取明细" : "暂无在投或录用稿件"))
                        .font(.callout).frame(maxWidth: .infinity)
                } else if medium || needsInlineRows(layout.sections) {
                    HStack {
                        Text("PaperDeck").font(.system(size: 12, weight: .bold))
                        Spacer()
                        Text("会议 \(value.conferences)  ·  期刊 \(value.journals)").font(.system(size: 10, weight: .semibold)).foregroundStyle(PaperInk.muted)
                    }.padding(.horizontal, 16).frame(height: size.height < 160 ? 22 : 25).background(PaperInk.header)
                    let entries = Array(preview.rows.prefix(medium ? 2 : WidgetSnapshot.Preview.capacity))
                    let space = size.height - (size.height < 160 ? 47 : 54) - entries.map(rowHeight).reduce(0, +)
                    rows(entries, extra: min(16, space / CGFloat(entries.count)), inline: true)
                } else {
                    ForEach(layout.sections) { section in
                        PaperGroupLabel(name: section.conference ? "会议投稿" : "期刊投稿",
                                        subtitle: section.id, count: section.groups.first?.rows.first?.sourceCount ?? section.count,
                                        platform: true, compact: true)
                            .padding(.horizontal, 16).frame(height: 26).background(PaperInk.header)
                        ForEach(section.groups) { group in
                            if section.conference, let row = group.rows.first {
                                VStack(alignment: .leading, spacing: 1) {
                                    PaperGroupLabel(name: group.id, subtitle: row.zone,
                                                    count: row.venueCount ?? group.rows.count, platform: false, compact: true)
                                    if let schedule = row.schedule {
                                        Text(verbatim: schedule).font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(PaperInk.muted).minimumScaleFactor(0.75)
                                    }
                                }.padding(.horizontal, 14).frame(height: row.schedule == nil ? 23 : 35)
                                    .overlay(alignment: .top) { rule }
                            }
                            rows(group.rows, extra: layout.extra)
                        }
                    }
                }
                Spacer(minLength: 0)
                footer.frame(height: size.height < 160 ? 21 : 25).overlay(alignment: .top) { rule }
            }.padding(.top, 4).frame(width: size.width, height: size.height, alignment: .top)
        }.lineLimit(1).monospacedDigit()
    }

    private var rule: some View { Rectangle().fill(PaperInk.rule).frame(height: 0.5) }
    private func rows(_ entries: [WidgetSnapshot.Row], extra: CGFloat, inline: Bool = false) -> some View {
        ForEach(entries.indices, id: \.self) { index in
            PaperDetailRow(row: entries[index], compact: true, inlineVenue: inline)
                .padding(.horizontal, 14).frame(height: rowHeight(entries[index]) + extra)
                .overlay(alignment: .top) { rule }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if value.needsAttention {
                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("部分未更新")
            } else if let date = value.lastUpdate {
                Text("更新于")
                Text(date, style:.time)
            } else {
                Text("等待首次刷新")
            }
            Spacer(minLength: 4)
            Link(destination: URL(string: "paperdeck://widget-selection")!) {
                Label("选择稿件", systemImage: "checklist").foregroundStyle(PaperInk.rose)
                    .fontWeight(.semibold).padding(.horizontal, 5).frame(height: 21).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Rectangle().fill(PaperInk.rule).frame(width: 1, height: 11).padding(.horizontal, 4)
            Text("查看全部 \(value.detailCount) 篇").foregroundStyle(PaperInk.rose).fontWeight(.semibold)
            Image(systemName:"chevron.right").foregroundStyle(PaperInk.rose).font(.system(size:9, weight:.bold))
        }.font(.system(size:10)).foregroundStyle(PaperInk.muted)
            .padding(.horizontal, 16).padding(.bottom, 3)
    }
}

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.overviewKind, provider: SummaryProvider(details: false)) { entry in
            SummaryView(entry: entry, details: false)
        }
        .configurationDisplayName("投稿总览")
        .description("查看在投、录用数量和最近更新时间，隐藏论文标题。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DetailWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.detailKind, provider: SummaryProvider(details: true)) { entry in
            SummaryView(entry: entry, details: true)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("投稿明细")
        .description("点「选择稿件」自选论文并排序。中号显示前 2 篇，大号最多 5 篇。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct PaperDeckWidgets: WidgetBundle {
    var body: some Widget {
        OverviewWidget()
        DetailWidget()
    }
}
