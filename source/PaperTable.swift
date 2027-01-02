import AppKit
import SwiftUI

private struct PaperResizeGrip: NSViewRepresentable {
    let onResize: (NSSize) -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> GripView { GripView() }

    func updateNSView(_ view: GripView, context: Context) {
        view.onResize = onResize
        view.onEnd = onEnd
    }

    final class GripView: NSView {
        var onResize: ((NSSize) -> Void)?
        var onEnd: (() -> Void)?
        private var start: (point: NSPoint, size: NSSize)?
        private var dragged = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            start = (NSEvent.mouseLocation, window.frame.size)
            dragged = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let current = NSEvent.mouseLocation
            dragged = true
            onResize?(NSSize(width: start.size.width + current.x - start.point.x,
                             height: start.size.height + start.point.y - current.y))
        }

        override func mouseUp(with event: NSEvent) {
            if dragged { onEnd?() }
            start = nil
            dragged = false
        }
    }
}

private struct AuthoredTitle: View {
    let title: String
    var roles: [AuthorRole] = []

    var body: some View {
        let marks = [
            roles.contains(.first) ? AuthorRole.first.marker : "",
            roles.contains(.second) ? AuthorRole.second.marker : "",
            roles.contains(.corresponding) || roles.contains(.last) ? AuthorRole.corresponding.marker : ""
        ].joined()
        let labels = roles.map(\.label).joined(separator: "、")
        Text(marks.isEmpty ? title : marks + " " + title)
            .fontWeight(.medium)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(labels.isEmpty ? title : title + "，" + labels)
            .help(labels.isEmpty ? title : labels)
    }
}

private struct AuthorRoleLegend: View {
    let rolesByPaper: [[AuthorRole]]
    let selected: AuthorRole?
    var compact = false
    let choose: (AuthorRole?) -> Void

    private func chip(_ role: AuthorRole, _ label: String) -> some View {
        let count = rolesByPaper.filter { $0.contains(role) }.count
        let active = role == selected
        return Button { choose(active ? nil : role) } label: {
            Text("\(role.marker) \(label) \(count)")
                .font(.caption.monospacedDigit().weight(active ? .semibold : .medium))
                .foregroundStyle(active ? accent : Color.white.opacity(0.88))
                .lineLimit(1).minimumScaleFactor(0.74)
                .padding(.horizontal, compact ? 2 : 5).frame(minHeight: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? accent.opacity(0.16) : Color.clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(role.label) \(count) 篇")
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(active ? "再次点击取消筛选" : "只看\(role.label)的在投和录用论文")
    }

    var body: some View {
        if compact {
            HStack(spacing: 0) {
                chip(.first, "一作")
                Spacer(minLength: 1)
                chip(.second, "二作")
                Spacer(minLength: 1)
                chip(.corresponding, "通讯")
                Spacer(minLength: 1)
                chip(.last, "尾作")
            }.frame(height: 24)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    chip(.first, "第一作者")
                    chip(.second, "第二作者")
                    chip(.corresponding, "通讯作者")
                    chip(.last, "尾作者")
                }.fixedSize(horizontal: true, vertical: false)
                HStack(spacing: 1) {
                    chip(.first, "一作")
                    chip(.second, "二作")
                    chip(.corresponding, "通讯")
                    chip(.last, "尾作")
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 0) {
                    HStack { chip(.first, "第一作者"); chip(.second, "第二作者") }
                    HStack { chip(.corresponding, "通讯作者"); chip(.last, "尾作者") }
                }
            }
        }
    }
}

@MainActor final class TransferChoices: ObservableObject {
    static let shared = TransferChoices()
    @Published private(set) var values = UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String: String] ?? [:]

    func choose(_ id: String?, for group: String) {
        values[group] = id
        UserDefaults.standard.set(values, forKey: SubmissionIndex.choiceKey)
    }
}

private struct TransferCommands: View {
    let index: SubmissionIndex
    let id: String

    var body: some View {
        if let decision = index.decisions[id] {
            Button("只统计这次投稿") { TransferChoices.shared.choose(id, for: decision.group) }
            Button("同名但不同论文，分开统计") {
                TransferChoices.shared.choose(SubmissionIndex.separate, for: decision.group)
            }
            if decision.manual {
                Button("恢复自动识别") { TransferChoices.shared.choose(nil, for: decision.group) }
            }
        }
    }
}

private extension View {
    @ViewBuilder func submissionStyle(_ index: SubmissionIndex, _ id: String) -> some View {
        let excluded = index.excluded(id)
        let row = self.strikethrough(excluded, color: .secondary)
            .opacity(excluded ? 0.57 : 1)
            .contentShape(Rectangle())
        if let decision = index.decisions[id] {
            let message = decision.current == nil ? "同名论文分开统计" :
                (decision.estimated ? "日期不全或相同，暂计入 " : "已计入 ") + decision.currentLabel
            row.help(message + "。右键可调整计数。")
                .accessibilityHint(message)
        } else if excluded {
            row.help("历史记录，不计入统计").accessibilityHint("不计入统计")
        } else {
            row
        }
    }
}

private struct TotalsRow: View {
    let index: SubmissionIndex
    let venue: Venue?
    let expanded: Bool
    var zoneLabel = ""
    var body: some View {
        let counts = venue.map(index.statistics)
        HStack(spacing: 3) {
            HStack(spacing: 6) {
                if venue != nil {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(accent).frame(width: 12)
                }
                Text(venue?.displayName ?? "会议 · \(zoneLabel)").lineLimit(1)
                    .help(venue?.displayName ?? "会议时间 · \(zoneLabel) · 可在首选项中更改")
                if let venue, let counts, !index.filtering, counts.total == 0, venue.count > 0 {
                    Text("历史 \(venue.count)").font(.caption).foregroundStyle(.secondary).fixedSize()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            cell("稿件", counts?.total)
            cell("在投", counts?.pending)
            cell("录用", counts?.accepted)
        }
    }
    private func cell(_ heading: String, _ value: Int?) -> some View {
        Text(value.map { String($0) } ?? heading).monospacedDigit().frame(width: 30)
    }
}

private struct SourceDisclosure: View {
    let title, source, summary: String
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold)).frame(width: 12)
                Text(title).font(.subheadline.weight(.semibold))
                Text(source).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent)
            .accessibilityLabel((expanded ? "收起 " : "展开 ") + title + " · " + source)
            .accessibilityValue(summary)
    }
}

private struct ConferenceScheduleSubtitle: View {
    let name: String
    let schedule: ConferenceSchedule
    private let details = State<Bool>(initialValue:false)

    private var fullLine: String {
        "Rebuttal \(schedule.rebuttal) | Notification \(schedule.notification)"
    }

    private var shortLine: String {
        // Keep years for cycles that cross New Year. The info button always shows the full times.
        let sameYear = schedule.rebuttal.prefix(4) == schedule.notification.prefix(4)
        func date(_ text: String) -> String {
            sameYear ? String(text.dropFirst(5)) : text
        }
        return "Rebuttal \(date(schedule.rebuttal)) | Notification \(date(schedule.notification))"
    }

    private var compactLine: String {
        let period = schedule.rebuttal.components(separatedBy: " → ")
        let start = String(period[0].dropFirst(5))
        let range = period.count == 2 ? "\(start)→\(period[1])" : String(period[0].dropFirst(5))
        let dates = schedule.notification.components(separatedBy: " – ")
        let day = String(dates[0].dropFirst(5))
        let notice = dates.count == 2 ? "\(day.prefix(5))–\(dates[1].prefix(5))" : day
        return "Rebuttal \(range) | Notification \(notice)"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                Text(fullLine).fixedSize()
                Text(shortLine).fixedSize()
                Text(compactLine).minimumScaleFactor(0.8).allowsTightening(true)
            }
            .lineLimit(1)
            .accessibilityLabel(fullLine)
            .help(fullLine)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 7)
            Button { details.wrappedValue.toggle() } label: {
                Image(systemName:"info.circle")
                    .padding(.bottom, 7)
                    .frame(width:22,height:20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(accent)
            .accessibilityLabel("\(name) 日程说明及官方链接")
            .help(schedule.note)
            .popover(isPresented: details.projectedValue) {
                VStack(alignment:.leading,spacing:8) {
                    Text(name).font(.headline)
                    Text(fullLine).font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.82)
                    Text(schedule.note).foregroundStyle(.secondary)
                    HStack {
                        Link("官方日程",destination:schedule.source)
                        if let url=schedule.alternateSource { Link("征稿页",destination:url) }
                    }.tint(accent)
                }.font(.caption).frame(width:430,alignment:.leading).fixedSize(horizontal:false,vertical:true).padding(14)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.leading, 18)
    }
}

// Keep data visibility separate from the set of accounts eligible to refresh.
struct PanelFeed: Identifiable {
    let id: String
    let name: String
    let total: Int
    let records: Int
    let timestamp: String
    let status: SubmissionRefreshStatus
    var unresolved = 0
    var includeInUpdates = true
    var configured = false
    var pendingRetry: SubmissionRetry?
    // The active badge, history and footer must all use the same local snapshot.
    var historyCount: Int { max(0, records - total) }
    static func summary(active: Int, records: Int, filtered: Bool, unresolved: Int = 0) -> String {
        var parts = [String]()
        if active > 0 { parts.append("\(active) 篇") }
        if !filtered && records > active { parts.append("历史 \(records - active) 篇") }
        if unresolved > 0 { parts.append("\(unresolved) 待读取") }
        return parts.joined(separator: " · ")
    }
    var footerStatus: SubmissionRefreshStatus {
        guard id != "conference", id != "cmt", id != "elsevier", case .succeeded(let auth) = status else { return status }
        return .succeeded([auth, "本机 \(records) 条"].compactMap { $0 }.joined(separator: " · "))
    }
    var historyOnly: Bool { total == 0 && records > 0 && unresolved == 0 }
    func showSection(filtered:Bool, showHistory:Bool) -> Bool {
        total > 0 || (!filtered && (unresolved > 0 || (historyOnly && showHistory)))
    }
    var priority:Int {
        switch status {
        case .failed, .partial, .retryReady: return 0
        case .running: return 1
        default: return 2
        }
    }
    static func updates(_ feeds:[Self]) -> [Self] {
        let current = feeds.filter { $0.includeInUpdates && ($0.configured || $0.total > 0 || $0.unresolved > 0 || $0.priority < 2) }
        return current.sorted { $0.priority < $1.priority }
    }
    @MainActor static func list(_ index:SubmissionIndex, _ review:PaperStore, _ ieee:IEEEStore,
                                _ springer:IEEEStore, _ tracker:ElsevierStore, _ publishers:PublisherStores) -> [Self] {
        func configured(_ primary: PortalLogin) -> Bool {
            let deck = AccountDeck.current
            return ([primary] + (deck?.extraLogins ?? [])).contains {
                $0.portal == primary.portal && (deck?.selected($0) ?? true) &&
                ($0.enabled || $0.dashboardConnected || $0.accountID != nil)
            }
        }
        func journal(_ id:String, _ store:IEEEStore, _ count:Int) -> Self {
            let snapshot = store.displaySnapshot
            return Self(id:id,name:store.login.portal.rawValue,total:count,records:snapshot?.manuscripts.count ?? 0,
                 timestamp:snapshot.map { SubmissionUpdateTime.format($0.date) } ?? "尚未同步",status:store.displayStatus,
                 configured:configured(store.login),pendingRetry:AccountDeck.current?.nextRetry(store.login.portal))
        }
        let open=review.platformSnapshot(.openReview), cmt=review.platformSnapshot(.cmt)
        return [
            Self(id:"conference",name:"OpenReview",total:index.openReviewTotals.total,
                 records:open.venues.reduce(0){$0+$1.count},
                 timestamp:SubmissionUpdateTime.recorded(open.date),status:review.displayStatus,configured:configured(review.login),
                 pendingRetry:AccountDeck.current?.nextRetry(.openReview)),
            Self(id:"cmt",name:"CMT",total:index.cmtTotals.total,
                 records:cmt.venues.reduce(0){$0+$1.count},
                 timestamp:SubmissionUpdateTime.recorded(cmt.date),status:AccountDeck.current?.cmt.displayStatus ?? .idle,
                 includeInUpdates:AccountDeck.current?.hasCMTConnection == true,configured:true,
                 pendingRetry:AccountDeck.current?.nextRetry(.cmt)),
            journal("ieee",ieee,index.ieeeTotals.total),
            journal("springer",springer,index.springerTotals.total),
            Self(id:"elsevier",name:"Elsevier",total:index.elsevierTotals.total,records:tracker.papers.count,
                 timestamp:tracker.updatedAt.map(SubmissionUpdateTime.format) ?? "尚未同步",status:tracker.status,
                 unresolved:tracker.entries.count-tracker.papers.count,configured:!tracker.entries.isEmpty,
                 pendingRetry:tracker.nextRetry)
        ] + publishers.stores.map { journal($0.login.portal.key,$0,index.journalTotals($0.login.portal.rawValue).total) }
    }
}

@MainActor
struct PanelConnections {
    static let symbol = "square.grid.2x2"

    let review:PaperStore
    let ieee:IEEEStore
    let springer:IEEEStore
    let tracker:ElsevierStore
    let publishers:PublisherStores
    var canRefresh:Bool { tracker.canRefresh || AccountDeck.current?.cmt.connected == true || AccountDeck.current?.extras.isEmpty == false || publishers.stores.contains(where:\.active) || review.connected || ieee.active || springer.active }
    func refresh() {
        AccountDeck.current?.refresh(.manual)
        tracker.refresh(automatic:false)
    }
    func open(_ id:String) {
        switch id {
        case "conference":AccountDeck.current?.open(.openReview)
        case "cmt":AccountDeck.current?.open(.cmt)
        case "ieee":AccountDeck.current?.open(.ieee)
        case "springer":AccountDeck.current?.open(.springer)
        case "elsevier":tracker.addSubmission()
        default:publishers.open(id)
        }
    }
}

// Keep the recovery action available even when the full status line doesn't fit.
private extension SubmissionRefreshStatus {
    func loginAction(for source: String) -> (site: Portal, label: String, issue: SubmissionIssue?)? {
        guard let site = source == "会议" ? Portal.openReview : Portal(rawValue:source) else { return nil }
        guard let detail = failureMessage, detail.contains("↗") || issue == .verification || issue == .signIn else { return nil }
        return (site, issue == .verification ? "需人工验证 ↗" : "查看官网 ↗", issue)
    }
}

// A local snapshot or a successful article lookup is not proof of a live login.
enum PanelLoginState: String, CaseIterable {
    case verify = "需人工验证", signIn = "需重新登录", retry = "可重试"
    case service = "服务异常", network = "网络异常", limited = "已限流"
    case failed = "刷新失败", partial = "部分成功"
    case refreshing = "刷新中", signedIn = "已登录", synced = "已同步"
    case waiting = "待刷新", cancelled = "已取消"

    var color: Color {
        switch self {
        case .verify, .signIn, .retry, .service, .network, .limited, .failed, .partial:
            return Color(red: 1, green: 0.73, blue: 0.49)
        case .refreshing: return Color(red: 0.48, green: 0.76, blue: 1)
        case .signedIn, .synced: return Color(red: 0.48, green: 0.88, blue: 0.61)
        case .waiting, .cancelled: return .secondary
        }
    }
    var attention: Bool {
        switch self {
        case .verify, .signIn, .retry, .service, .network, .limited, .failed, .partial: return true
        default: return false
        }
    }
}

extension SubmissionRefreshStatus {
    var panelState: PanelLoginState {
        switch self {
        case .idle: return .waiting
        case .cancelled: return .cancelled
        case .retryReady: return .retry
        case .running(let message):
            return message.contains("请完成") && message.contains("验证") ? .verify : .refreshing
        case .succeeded: return .signedIn
        case .partial, .failed:
            switch issue {
            case .verification: return .verify
            case .signIn: return .signIn
            case .limited: return .limited
            case .service: return .service
            case .network: return .network
            case .other, nil:
                if case .partial = self { return .partial }
                return .failed
            }
        }
    }
}

extension PanelFeed {
    var loginState: PanelLoginState {
        if case .succeeded = status, ["elsevier","bmj","scholarone"].contains(id) { return .synced }
        return status.panelState
    }

    var refreshDetail: String {
        switch footerStatus {
        case .idle: return timestamp == "尚未同步" ? "尚未同步" : "显示上次保存的数据"
        case .retryReady: return "等待已结束，点击刷新重试"
        case .running(let message): return message
        case .failed(let message): return "刷新失败 · " + message
        case .partial(let message): return "部分成功 · " + message
        case .succeeded(let message): return "刷新成功" + (message.map { " · " + $0 } ?? "")
        case .cancelled: return "刷新已取消"
        }
    }
}

struct PlatformStatusBar: View {
    let feeds: [PanelFeed]
    @State private var expanded = false

    private func indicator(_ state: PanelLoginState, name: String? = nil, count: Int? = nil) -> some View {
        HStack(spacing: 4) {
            Circle().fill(state.color).frame(width: 6, height: 6)
            if let name { Text(name).foregroundStyle(.white.opacity(0.88)).fontWeight(.semibold) }
            Text(state.rawValue + (count.map { " \($0)" } ?? "")).foregroundStyle(state.color)
        }
    }

    var body: some View {
        let counts = Dictionary(grouping: feeds, by: \.loginState).mapValues(\.count)
        let attention = feeds.filter { $0.loginState.attention }.count
        Button { expanded.toggle() } label: {
            HStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        ForEach(feeds) { feed in
                            indicator(feed.loginState, name: feed.name)
                        }
                    }.fixedSize()
                    HStack(spacing: 12) {
                        ForEach(PanelLoginState.allCases, id: \.self) { state in
                            if let count = counts[state] { indicator(state, count: count) }
                        }
                    }.fixedSize()
                    HStack(spacing: 12) {
                        Text("共 \(feeds.count) 个平台").foregroundStyle(.secondary)
                        if let signedIn = counts[.signedIn] { indicator(.signedIn, count: signedIn) }
                        if attention > 0 {
                            Text("异常 \(attention)").foregroundStyle(PanelLoginState.failed.color)
                        } else if let busy = counts[.refreshing] {
                            indicator(.refreshing, count: busy)
                        }
                    }.fixedSize()
                    Text(attention > 0 ? "\(attention) 个平台异常" : "\(feeds.count) 个平台")
                        .foregroundStyle(attention > 0 ? Color.orange : .secondary).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Text("详情")
                    Image(systemName: expanded ? "chevron.down" : "chevron.up").font(.system(size: 9, weight: .bold))
                }.foregroundStyle(accent).fixedSize()
            }
            .font(.caption.monospacedDigit().weight(.medium)).lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 21).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("查看各平台的登录状态、刷新时间和结果")
        .accessibilityLabel("刷新详情")
        .accessibilityValue(feeds.map { $0.name + " " + $0.loginState.rawValue }.joined(separator: "，"))
        .popover(isPresented: $expanded, arrowEdge: .bottom) {
            PlatformRefreshDetails(feeds: feeds) { expanded = false }
        }
    }
}

struct PlatformRefreshDetails: View {
    let feeds: [PanelFeed]
    let close: () -> Void
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("刷新详情").font(.headline)
                Text("\(feeds.count) 个平台").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("关闭刷新详情")
            }.padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(feeds) { feed in
                        if feed.id != feeds.first?.id { Divider() }
                        row(feed)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { contentHeight = $0 }
            }.frame(height: min(324, contentHeight > 0 ? contentHeight : CGFloat(feeds.count) * 65))
        }
        .padding(.horizontal, 15).padding(.top, 10).padding(.bottom, 5)
        .frame(width: 350).preferredColorScheme(.dark)
    }

    private func row(_ feed: PanelFeed) -> some View {
        let state = feed.loginState
        let action = feed.status.loginAction(for: feed.name)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(feed.name).font(.subheadline.bold()).foregroundStyle(.white)
                Spacer(minLength: 4)
                if let action {
                    Button {
                        close()
                        AccountDeck.current?.open(action.site, issue:action.issue)
                    } label: {
                        HStack(spacing: 3) {
                            Text(state.rawValue)
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("打开 \(feed.name) 官网")
                        .accessibilityLabel("\(feed.name) \(state.rawValue)，打开官网")
                } else {
                    Text(state.rawValue)
                }
            }.font(.caption.bold()).foregroundStyle(state.color)
            Text(feed.refreshDetail).font(.caption).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let retry = feed.pendingRetry, SubmissionClock.enabled(), state == .network || state == .service {
                Text(retry.hint).font(.caption2.monospacedDigit()).foregroundStyle(state.color)
            }
            if !feed.timestamp.isEmpty && feed.timestamp != "尚未同步" {
                Text("上次更新 · " + feed.timestamp).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 8).padding(.trailing, 6)
    }
}

private struct PaperTotalBadge: View {
    let total: Int
    var compact = false

    var body: some View {
        Text(compact ? "\(total) 篇" : "共 \(total) 篇")
            .bold().monospacedDigit().lineLimit(1).foregroundStyle(accent)
            .padding(.horizontal, compact ? 6 : 8).padding(.vertical, compact ? 2 : 3)
            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 0.7))
    }
}

private enum SubmissionTableStyle {
    static let background = RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(Color(red: 0.115, green: 0.106, blue: 0.118))
    static var rule: some View {
        Rectangle().fill(PaperInk.muted.opacity(0.19)).frame(height: 0.7)
    }
    static func status(_ value: PaperStatus?) -> Color {
        switch value {
        case .pending: return PaperInk.amber
        case .accepted: return PaperInk.mint
        case .rejected, .deskRejected: return Color(red: 1, green: 0.57, blue: 0.57)
        case .withdrawn, nil: return PaperInk.muted
        }
    }
}

private struct PaperDetails: View {
    let index: SubmissionIndex
    let venue: Venue
    private let contentWidth = State<CGFloat>(initialValue: 0)
    // On a narrow ARR panel, give the title its own line rather than stacking score columns.
    private var titleAbove: Bool { venue.isARR && contentWidth.wrappedValue < 442 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let papers = venue.papers {
                detailRow("编号", "论文标题", "Average Rating", nil,
                          overall: venue.isARR ? "Overall Assessment" : nil)
                    .font(.caption2.weight(.semibold)).foregroundStyle(PaperInk.muted)
                ForEach(papers.filter { index.visible(venue.attemptID($0)) }, id: \.number) { paper in
                    SubmissionTableStyle.rule
                    detailRow(paper.number, paper.title, ratingText(paper.averageRating), paper.status,
                              overall: overallText(paper.overallAssessments), roles: index.resolved(venue.attemptID(paper),paper.authorRoles))
                        .font(.caption)
                        .submissionStyle(index, venue.attemptID(paper))
                        .contextMenu {
                            TransferCommands(index: index, id: venue.attemptID(paper))
                            SubmissionRemovalMenu(id: venue.attemptID(paper), reference: venue.displayName + " #" + paper.number)
                        }
                }
            } else {
                Text("点击刷新以载入逐篇明细").font(.caption).padding(.vertical, 8)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth.wrappedValue = $0 }
            .padding(.horizontal, 8)
            .background(SubmissionTableStyle.background)
    }
    private func formattedScore(_ score: String?, maximum: Int?) -> String {
        guard let score, score.contains(where: \.isNumber) else { return "—" }
        guard let maximum, !score.contains("/") else { return score }
        return "\(score)/\(maximum)"
    }

    private func ratingText(_ score: String?) -> String {
        formattedScore(score, maximum: venue.ratingMaximum)
    }

    private func overallText(_ scores: [String]?) -> String? {
        guard let maximum = venue.overallAssessmentMaximum else { return nil }
        let values = (scores ?? []).map { formattedScore($0, maximum: maximum) }.filter { $0 != "—" }
        return values.isEmpty ? "—" : values.joined(separator: " · ")
    }

    private func detailRow(_ id: String, _ title: String, _ rating: String, _ status: PaperStatus?,
                           overall: String? = nil, roles: [AuthorRole] = []) -> some View {
        let header = status == nil
        let identity = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(id).monospacedDigit().frame(width: 42, alignment: .leading)
            AuthoredTitle(title: title, roles: roles).frame(maxWidth: .infinity, alignment: .leading)
        }
        let metrics = HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !venue.isCMT {
                scoreCell(rating, label: "Average Rating", color: PaperInk.sky, header: header)
                    .frame(width: 88)
            }
            if let overall {
                scoreCell(overall, label: "Overall Assessment", color: PaperInk.rose, header: header)
                    .frame(width: 116)
            }
            Text(status?.label ?? "状态")
                .fontWeight(header ? .semibold : .bold)
                .foregroundStyle(SubmissionTableStyle.status(status))
                .lineLimit(1).minimumScaleFactor(0.87)
                .frame(width: 50, alignment: .trailing)
        }
        return VStack(alignment: .leading, spacing: 4) {
            if titleAbove {
                if !header { identity }
                metrics.frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    identity
                    metrics
                }
            }
        }.padding(.vertical, header ? 5 : 6)
    }

    private func scoreCell(_ text: String, label: String, color: Color, header: Bool) -> some View {
        Text(verbatim: text).monospacedDigit().fontWeight(header ? .semibold : .bold)
            .foregroundStyle(header || text == "—" ? PaperInk.muted : color)
            .lineLimit(header ? 1 : nil).allowsTightening(header)
            .minimumScaleFactor(header ? 0.85 : 1)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(header ? text : "\(label) \(text)")
    }
}

private struct JournalReference: View {
    let publication: String
    let number: String
    let compact: Bool

    var body: some View {
        let id = number.isEmpty ? "待分配稿号" : number
        let full = publication.isEmpty ? id : publication + " · " + id
        Text(compact ? id : full)
            .font(.caption2.weight(.medium)).foregroundStyle(PaperInk.muted)
            .fixedSize(horizontal: false, vertical: true)
            .help(full)
            .accessibilityLabel(full)
    }
}

private struct JournalSection: View {
    let compact: Bool
    let index: SubmissionIndex
    @ObservedObject var store: IEEEStore
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        let count = index.journalTotals(store.login.portal.rawValue).total
        HStack(spacing: 4) {
            SourceDisclosure(title: "期刊投稿", source: store.login.portal.rawValue,
                             summary: PanelFeed.summary(active: count, records: store.displaySnapshot?.manuscripts.count ?? 0, filtered: index.filtering),
                             expanded: expanded, toggle: toggle)
            Button(action: { AccountDeck.current?.open(store.login.portal) }) {
                Image(systemName: store.displaySnapshot == nil ? "person.crop.circle.badge.plus" : "arrow.up.right")
                    .frame(width: 22, height: 26)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent)
                .help("打开 \(store.login.portal.rawValue) 登录或投稿后台")
                .accessibilityLabel("打开 \(store.login.portal.rawValue) 登录或投稿后台")
        }.font(.subheadline)

        if expanded {
            VStack(alignment: .leading, spacing: 0) {
                if let snapshot = store.displaySnapshot {
                    if snapshot.manuscripts.isEmpty {
                        Text("\(store.login.portal.rawValue) 暂无投稿").font(.caption).padding(.vertical, 6)
                    } else {
                        HStack {
                            Text(compact ? "论文标题 / 编号" : "论文标题 / 期刊 / 编号")
                            Spacer()
                            Text("投稿状态")
                        }.font(.caption2.weight(.semibold)).foregroundStyle(PaperInk.muted).padding(.vertical, 5)
                        ForEach(snapshot.manuscripts.filter { index.visible($0.attemptID) }, id: \.attemptID) { paper in
                            SubmissionTableStyle.rule
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    AuthoredTitle(title: paper.title, roles: index.resolved(paper.attemptID,paper.authorRoles))
                                    JournalReference(publication: paper.publication, number: paper.displayNumber, compact: compact)
                                    if let progress=paper.scholarProgress {
                                        if !paper.reviewVersion.isEmpty {Text(verbatim:paper.reviewVersion).font(.caption2).foregroundStyle(PaperInk.rose)}
                                        ElsevierProgressView(submitted:paper.submittedDay,progress:progress)
                                    }
                                    if paper.retained == true {
                                        Text("官网本次未返回 · 上次记录").font(.caption2).foregroundStyle(.orange)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Text(paper.status).fontWeight(.semibold)
                                    .foregroundStyle(SubmissionTableStyle.status(paper.category)).multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true).frame(width: 98, alignment: .trailing)
                            }.font(.caption).padding(.vertical, 5)
                                .submissionStyle(index, paper.attemptID)
                                .contextMenu {
                                    TransferCommands(index: index, id: paper.attemptID)
                                    SubmissionRemovalMenu(id: paper.attemptID, reference: paper.source + " · " + paper.displayNumber)
                                }
                        }
                    }
                } else {
                    Button("登录 \(store.login.portal.rawValue) 以读取作者投稿") {
                        AccountDeck.current?.open(store.login.portal)
                    }
                        .buttonStyle(.link).font(.caption).padding(.vertical, 6)
                }
            }.padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SubmissionTableStyle.background)
                .padding(.bottom, 5)
        }
        Divider()
    }
}

private struct ElsevierSection: View {
    let index: SubmissionIndex
    @ObservedObject var store: ElsevierStore
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        let unresolved = index.filtering ? 0 : store.entries.count - store.papers.count
        let tracked = index.elsevierTotals.total
        let summary = PanelFeed.summary(active: tracked, records: store.papers.count,
                                        filtered: index.filtering, unresolved: unresolved)
        HStack(spacing: 4) {
            SourceDisclosure(title: "期刊投稿", source: "Elsevier",
                             summary: summary,
                             expanded: expanded, toggle: toggle)
            Button(action: store.addSubmission) {
                Image(systemName: "plus").frame(width: 22, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent).disabled(store.refreshing)
                .help("按稿号和通讯作者姓名查询").accessibilityLabel("添加 Elsevier 投稿")
        }.font(.subheadline)

        if expanded {
            VStack(alignment: .leading, spacing: 0) {
                if store.entries.isEmpty {
                    Button("按稿号查询", action: store.addSubmission)
                        .buttonStyle(.link).font(.caption).padding(.vertical, 6)
                } else {
                    HStack {
                        Text("论文标题 / 期刊 / 编号")
                        Spacer()
                        Text("投稿状态")
                    }.font(.caption2.weight(.semibold)).foregroundStyle(PaperInk.muted).padding(.vertical, 5)
                    ForEach(store.sortedEntries.filter { index.visible($0.paper?.attemptID ?? "") }) { entry in
                        SubmissionTableStyle.rule
                        VStack(alignment:.leading, spacing:5) {
                            HStack(alignment:.firstTextBaseline,spacing:8) {
                                if let paper = entry.paper {
                                    JournalReference(publication:paper.publication,number:paper.number,compact:false)
                                }
                                Spacer(minLength:0)
                                Text(entry.paper?.status ?? "—").fontWeight(.semibold)
                                    .foregroundStyle(SubmissionTableStyle.status(entry.paper?.category))
                                    .multilineTextAlignment(.trailing).fixedSize(horizontal:false,vertical:true)
                                Button(entry.action) { store.recheck(entry) }
                                    .buttonStyle(.link).disabled(store.refreshing)
                                    .help(entry.pause?.hint ?? (entry.resultURL == nil ? "手动查询这篇稿件" : "复用官网详情页，遇到安全验证时打开窗口"))
                            }
                            if let paper = entry.paper {
                                AuthoredTitle(title:paper.title,roles:index.resolved(paper.attemptID,paper.authorRoles))
                                ElsevierProgressView(submitted:ElsevierPaper.calendarDay(paper.submittedOn),progress:paper.progress)
                                if paper.statusUpdatedOn == nil, let activity=paper.lastReviewActivity {
                                    Text("最近审稿活动 · \(activity)").font(.caption2).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Elsevier 稿件待读取")
                            }
                            if let error = entry.pause?.hint ?? entry.error {
                                Text(error).font(.caption2).foregroundStyle(Color.orange)
                                    .fixedSize(horizontal:false,vertical:true)
                            }
                        }.font(.caption).padding(.vertical,7)
                            .id(entry.id)
                            .submissionStyle(index, entry.paper?.attemptID ?? "")
                            .contextMenu {
                                if let paper = entry.paper {
                                    TransferCommands(index: index, id: paper.attemptID)
                                    SubmissionRemovalMenu(id: paper.attemptID, reference: "Elsevier · " + paper.number, manual: true)
                                }
                            }
                    }
                }
            }.padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SubmissionTableStyle.background)
                .padding(.bottom, 5)
        }
        Divider()
    }
}

private struct UpdateControl: View {
    @ObservedObject var updates: Updater

    private var tint: Color {
        switch updates.phase {
        case .failed: return .orange
        case .available, .waiting: return .yellow
        default: return accent
        }
    }

    var body: some View {
        Button(action: updates.manual) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    if updates.phase == .idle {
                        Text("v" + updates.version).foregroundStyle(.secondary)
                    }
                    Text(updates.phase.label)
                }.fixedSize()
                Text(updates.phase.label).fixedSize()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(updates.phase.busy)
        .help(updates.help + "。每 12 小时检查，右键可设置自动安装。")
        .accessibilityLabel(updates.help)
        .contextMenu {
            Button("检查更新…  v" + updates.version, action: updates.manual)
            Button(ChangeLogWindow.menuTitle) { ChangeLogWindow.shared.show() }
            Link("帮助", destination: URL(string: "https://paperdeck-mac.vercel.app/#questions")!)
            Button("反馈…") { FeedbackPanel.show() }
            Button(action: updates.toggle) {
                Label("自动安装更新", systemImage: updates.automatic ? "checkmark.circle.fill" : "circle")
            }
        }
    }
}

// Both windows observe the same stores. A cached snapshot alone does not imply a successful refresh.
private struct SyncBadge {
    let source: String
    let label: String
    let color: Color
    let tooltip: String
    let time: String
    let loginAction: (site: Portal, label: String, issue: SubmissionIssue?)?

    init(_ source: String, _ status: SubmissionRefreshStatus, _ timestamp: String,
         limited: Bool = false, paused: Bool = false) {
        self.source = source
        loginAction = status.loginAction(for:source)
        let stamp = timestamp.prefix { $0 != "（" }
        if stamp.count >= 10, stamp.dropFirst(4).first == "-" {
            time = stamp.dropFirst(5).replacingOccurrences(of: "-", with: "/")
        } else { time = "—" }
        let detail: String
        switch status {
        case .retryReady:
            (label, color, detail) = ("可重试", .cyan, "等待已结束，点击刷新重试")
        case .running(let progress):
            (label, color, detail) = ("更新中", .cyan, progress)
        case .succeeded(let message):
            (label, color, detail) = ("正常", .mint, message ?? "刷新成功")
        case .partial(let error):
            (label, color, detail) = ("部分", .orange, error)
        case .failed(let error):
            (label, color, detail) = (limited ? "受限" : "失败", Color(red: 1, green: 0.5, blue: 0.46), error)
        case .cancelled:
            (label, color, detail) = ("取消", .gray, "刷新已取消")
        case .idle:
            if limited { (label, color, detail) = ("受限", .orange, "访问受限") }
            else if paused { (label, color, detail) = ("暂停", .orange, "自动登录已暂停") }
            else if timestamp.isEmpty || timestamp == "尚未同步" {
                (label, color, detail) = ("未同步", .gray, "尚未同步")
            } else {
                (label, color, detail) = ("缓存", .white.opacity(0.72), "显示上次保存的数据")
            }
        }
        tooltip = source + " · " + detail + (timestamp.isEmpty || timestamp == "尚未同步" ? "" : "\n更新时间 · " + timestamp)
    }
}

enum CompactVenue {
    private static let journalNames = [
        "IEEE Transactions on Pattern Analysis and Machine Intelligence": "TPAMI",
        "IEEE Transactions on Multimedia": "TMM",
        "IEEE Transactions on Audio, Speech and Language Processing": "TASLP",
        "IEEE Transactions on Circuits and Systems for Video Technology": "TCSVT",
        "IEEE Transactions on Knowledge and Data Engineering": "TKDE",
        "IEEE Transactions on Image Processing": "TIP",
        "IEEE Transactions on Neural Networks and Learning Systems": "TNNLS",
        "IEEE Transactions on Signal Processing": "TSP",
        "IEEE Transactions on Information Theory": "TIT"
    ]

    static func shortName(_ name: String, conference: Bool) -> String {
        if let short = Self.journalNames[name] { return short }
        if conference {
            return name.replacingOccurrences(of: " · 长文", with: "")
                .replacingOccurrences(of: " · 第一轮", with: " R1")
                .replacingOccurrences(of: "ACL ARR · ", with: "ARR ")
                .replacingOccurrences(of: " 年 ", with: ".")
                .replacingOccurrences(of: " 月", with: "")
        }
        return name.count > 18 ? String(name.prefix(17)) + "…" : name
    }
}

private struct MiniSource {
    let badge: SyncBadge
    let counts: SubmissionCounts
    let progress: String
    let distribution: [(name: String, count: Int)]

    init(_ badge: SyncBadge, _ counts: SubmissionCounts, _ progress: String, _ groups: [(String, Int)]) {
        self.badge = badge
        self.counts = counts
        self.progress = progress
        var sums = [String: Int]()
        for (name, count) in groups where count > 0 && !name.isEmpty {
            sums[name, default: 0] += count
        }
        distribution = sums.map { ($0.key, $0.value) }.sorted { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0 < rhs.0 }
            return lhs.1 > rhs.1
        }
    }

    func summary(_ limit: Int) -> AttributedString {
        guard counts.total > 0 else {
            return AttributedString(badge.label == "未同步" ? "尚未读取投稿列表" : "暂无匹配稿件")
        }
        func quantity(_ label: String) -> AttributedString {
            var value = AttributedString(label)
            value.foregroundColor = accent
            value.font = Font.system(size: 11, weight: .bold).monospacedDigit()
            return value
        }
        var line = AttributedString()
        let shown = distribution.prefix(limit)
        for group in shown {
            if !line.characters.isEmpty { line += AttributedString("  ·  ") }
            line += AttributedString(CompactVenue.shortName(group.name, conference: ["会议","OpenReview","CMT"].contains(badge.source)) + " ")
            line += quantity("×" + String(group.count))
        }
        let others = counts.total - shown.reduce(0) { $0 + $1.count }
        if others > 0 {
            if !line.characters.isEmpty { line += AttributedString("  ·  ") }
            line += AttributedString("其余 ")
            line += quantity(String(others))
            line += AttributedString(" 篇")
        }
        return line
    }

    var help: String {
        let details = distribution.map { "\($0.name)  \($0.count)" }
        return ([badge.tooltip, "在投 \(counts.pending) · 录用 \(counts.accepted)"] + details).joined(separator: "\n")
    }
}

private struct MiniOverview: View {
    let totals: SubmissionCounts
    let sources: [MiniSource]
    let extra: Int
    let attention: Bool
    let roles: [[AuthorRole]]
    let selected: AuthorRole?
    let select: (AuthorRole?) -> Void
    let busy: Bool
    let restore: () -> Void
    let refresh: () -> Void
    private let hovering = State<Bool>(initialValue: false)
    private let pendingColor = Color(red: 1, green: 0.47, blue: 0.67)

    private func sourceRow(_ source: MiniSource) -> some View {
        let badge = source.badge
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(badge.source).fontWeight(.semibold)
                Text("\(source.counts.total)").fontWeight(.bold).foregroundStyle(accent)
                Text(source.progress).font(.system(size: 11)).foregroundStyle(.white.opacity(0.86))
                Spacer(minLength: 1)
                Circle().fill(badge.color).frame(width: 6, height: 6)
                if let action = badge.loginAction {
                    Button(action.label) { AccountDeck.current?.open(action.site, issue:action.issue) }
                        .buttonStyle(.plain).foregroundStyle(badge.color).font(.system(size: 10, weight: .medium))
                } else {
                    Text(badge.label).foregroundStyle(badge.color).font(.system(size: 10, weight: .medium))
                }
                Text(badge.time).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
            }.font(.system(size: 12)).frame(height: 17)
            ViewThatFits(in: .horizontal) {
                ForEach([4, 3, 2, 1], id: \.self) { limit in
                    Text(source.summary(limit)).fixedSize()
                }
                Text(source.summary(1))
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.82))
            .frame(height: 15)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle()).help(source.help)
        .accessibilityElement(children: .combine).accessibilityHint(source.help)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button(action: restore) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(accent)
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().interpolation(.high).frame(width: 22, height: 22)
                        PaperTotalBadge(total: totals.total, compact: true).font(.system(size: 16, weight: .bold))
                    }.frame(height: 26).contentShape(Rectangle())
                }.help("展开论文表格，保留当前筛选").accessibilityLabel("最大化").accessibilityValue("共 \(totals.total) 篇")
                Spacer(minLength: 1)
                if extra > 0 || attention {
                    Button(attention ? "!" : "+\(extra)",action:restore).help("展开查看全部平台状态")
                        .foregroundStyle(attention ? Color.orange : accent).accessibilityLabel(attention ? "刷新异常，展开查看" : "另有 \(extra) 个平台")
                }
                Text("在投 \(totals.pending)").foregroundStyle(pendingColor)
                Spacer(minLength: 2)
                Text("录用 \(totals.accepted)").foregroundStyle(accent)
                Spacer(minLength: 1)
                Button(action: refresh) {
                    Image(systemName: busy ? "hourglass" : "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 24, height: 26).contentShape(Rectangle())
                }.disabled(busy).foregroundStyle(accent).accessibilityLabel("刷新投稿状态").help("刷新投稿状态")
            }.font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.78)
            GeometryReader { geo in
                let unit = geo.size.width / CGFloat(max(1, totals.total))
                HStack(spacing: 0) {
                    Rectangle().fill(pendingColor).frame(width: unit * CGFloat(totals.pending))
                    Rectangle().fill(accent).frame(width: unit * CGFloat(totals.accepted))
                }
            }.frame(height: 3).background(.white.opacity(0.14)).clipShape(Capsule())
                .padding(.vertical, 4).accessibilityHidden(true)
            AuthorRoleLegend(rolesByPaper: roles, selected: selected, compact: true, choose: select)
            ForEach(sources, id: \.badge.source) { source in
                Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.vertical, 4)
                sourceRow(source)
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white).monospacedDigit()
        .shadow(color: .black.opacity(0.4), radius: 0.5, y: 0.5)
        .padding(.horizontal, 12).frame(width: MiniPaperPanel.width)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous)
            .fill(Color(red: 0.08, green: 0.045, blue: 0.068).opacity(hovering.wrappedValue ? 0.88 : 0.56)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.16)))
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering.wrappedValue = inside } }
        .preferredColorScheme(.dark)
    }
}

struct MiniPaperPanel: View {
    static let width: CGFloat = 322
    static func size(rows:Int) -> NSSize {
        NSSize(width:width,height:79 + CGFloat(min(2,rows)) * 43)
    }
    @ObservedObject private var choices = TransferChoices.shared
    @ObservedObject var store: PaperStore
    @ObservedObject var ieee: IEEEStore
    @ObservedObject var springer: IEEEStore
    @ObservedObject var publishers: PublisherStores
    @ObservedObject var elsevier: ElsevierStore
    @ObservedObject var sizing: PaperPanelSizing
    #if !LOCAL_WIDGET
    @ObservedObject var updates: Updater
    #endif
    let resize: (NSSize) -> Void
    let restore: () -> Void

    private func sources(_ index: SubmissionIndex) -> [MiniSource] {
        func included(_ id: String) -> Bool { index.visible(id) && !index.excluded(id) }
        let open=store.platformSnapshot(.openReview)
        let venues = open.venues
        let rated = venues.reduce(0) { count, venue in
            count + (venue.papers ?? []).filter { paper in
                guard included(venue.attemptID(paper)) else { return false }
                let ratings = [paper.averageRating ?? ""] + (paper.overallAssessments ?? [])
                return ratings.contains { $0.contains(where: \.isNumber) }
            }.count
        }
        let journals = (ieee.displaySnapshot?.manuscripts ?? []).filter { included($0.attemptID) }
        let reviewing = journals.filter { $0.status.localizedCaseInsensitiveContains("under review") }.count
        let conference = SyncBadge(index.cmtTotals.total>0 ? "OpenReview" : "会议", store.displayStatus, SubmissionUpdateTime.recorded(open.date),
                                   limited: store.login.limited, paused: store.login.paused)
        let journal = SyncBadge("IEEE", ieee.displayStatus, ieee.displaySnapshot.map { SubmissionUpdateTime.format($0.date) } ?? "",
                                limited: ieee.login.limited, paused: ieee.login.paused)
        var rows = [
            MiniSource(conference, index.openReviewTotals, "有评分 \(rated)", venues.map { ($0.displayName, index.statistics($0).total) }),
            MiniSource(journal, index.ieeeTotals, "审稿中 \(reviewing)", journals.map { ($0.publication, 1) })
        ]
        if let deck=AccountDeck.current, deck.hasCMTConnection || index.cmtTotals.total > 0 {
            let cmt=deck.cmt
            let data=store.platformSnapshot(.cmt)
            let badge=SyncBadge("CMT",cmt.displayStatus,SubmissionUpdateTime.recorded(data.date),
                                limited:cmt.connected && cmt.login.limited,paused:cmt.connected && cmt.login.paused)
            rows.insert(MiniSource(badge,index.cmtTotals,"在投 \(index.cmtTotals.pending)",data.venues.map{($0.displayName,index.statistics($0).total)}),at:1)
        }
        for journal in [springer] + publishers.stores where journal.active || journal.displaySnapshot != nil {
            let papers=(journal.displaySnapshot?.manuscripts ?? []).filter { included($0.attemptID) }
            let name=journal.login.portal.rawValue
            let counts=index.journalTotals(name)
            let badge=SyncBadge(name,journal.displayStatus,journal.displaySnapshot.map { SubmissionUpdateTime.format($0.date) } ?? "",
                                limited:journal.login.limited,paused:journal.login.paused)
            rows.append(MiniSource(badge,counts,"在投 \(counts.pending)",papers.map { ($0.publication,1) }))
        }
        if !elsevier.entries.isEmpty {
            let papers = elsevier.papers.filter { included($0.attemptID) }
            let completed = papers.filter { (Int($0.reviewsCompleted ?? "") ?? 0) > 0 }.count
            let badge = SyncBadge("Elsevier", elsevier.status, elsevier.updatedAt.map(SubmissionUpdateTime.format) ?? "")
            rows.append(MiniSource(badge, index.elsevierTotals, "有审回 \(completed)", papers.map { ($0.publication, 1) }))
        }
        return rows.filter { $0.counts.total > 0 || $0.badge.loginAction != nil }
    }

    private var submissionIndex: SubmissionIndex {
        SubmissionIndex(venues: store.displaySnapshot.venues, ieee: (ieee.displaySnapshot?.manuscripts ?? []) + (springer.displaySnapshot?.manuscripts ?? []) + publishers.displayPapers,
                                    elsevier: elsevier.papers, choices: choices.values, role: sizing.selectedRole)
    }

    var initialSize:NSSize { Self.size(rows:sources(submissionIndex).count) }

    var body:some View {
        let index=submissionIndex
        let rows = sources(index)
        let alerts=PanelFeed.list(index,store,ieee,springer,elsevier,publishers).contains { $0.priority==0 }

        let connections=PanelConnections(review:store,ieee:ieee,springer:springer,tracker:elsevier,publishers:publishers)
        let panel = MiniOverview(totals: index.totals, sources: Array(rows.prefix(2)), extra:max(0,rows.count-2), attention:alerts, roles: index.roles,
                                 selected: sizing.selectedRole, select: { sizing.selectedRole = $0 },
                                 busy: AccountDeck.current?.busy == true || store.refreshing || ieee.refreshing || springer.refreshing || publishers.busy || elsevier.refreshing,
                                 restore: restore) {
            if connections.canRefresh { connections.refresh() } else { restore() }
        }.onChange(of: rows.count, initial:true) { _, count in
            resize(Self.size(rows:count))
        }
        #if LOCAL_WIDGET
        panel
        #else
        panel.disabled(updates.installing)
        #endif
    }
}

struct PaperPanel: View {
    @ObservedObject private var choices = TransferChoices.shared
    @ObservedObject var store: PaperStore
    @ObservedObject var ieee: IEEEStore
    @ObservedObject var springer: IEEEStore
    @ObservedObject var publishers: PublisherStores
    @ObservedObject var elsevier: ElsevierStore
    @ObservedObject var sizing: PaperPanelSizing
    @ObservedObject var updates: Updater
    let onHeightChange: (CGFloat) -> Void
    let onResize: (NSSize) -> Void
    let onResizeEnd: () -> Void
    private let compactJournals = State<Bool>(initialValue: true)
    private let tableHeight = State<CGFloat>(initialValue: 128)
    let minimize: () -> Void
    @Environment(\.cleanHistory) private var cleanHistory
    private let historyState=State(initialValue:false)
    private let importedID = State<String?>(initialValue: nil)
    private let platformState=State(initialValue:false)
    @AppStorage(ConferenceClock.key) private var conferenceZone = ConferenceClock.defaultID
    @Environment(\.timeZone) private var systemTimeZone
    @AppStorage("showCMTSubmissions") private var cmtExpanded = true
    @AppStorage("showConferenceSubmissions") private var conferencesExpanded = true
    @AppStorage("showJournalSubmissions") private var journalsExpanded = false
    private let openPublishersState = State(initialValue:Set<String>())
    private var openPublishers: Set<String> {
        get { openPublishersState.wrappedValue }
        nonmutating set { openPublishersState.wrappedValue = newValue }
    }
    @AppStorage("showSpringerSubmissions") private var springerExpanded = false
    @AppStorage("showElsevierSubmissions") private var elsevierExpanded = false

    private let collapsedState = State<Set<String>>(initialValue: [])
    private var selectedRole: AuthorRole? { sizing.selectedRole }
    private var collapsed: Set<String> {
        get { collapsedState.wrappedValue }
        nonmutating set { collapsedState.wrappedValue = newValue }
    }

    private func select(_ role: AuthorRole?) {
        sizing.selectedRole = role
    }

    // Filtered results start expanded without changing saved disclosure settings.
    private func expanded(_ key: String, _ original: Bool) -> Bool {
        selectedRole == nil ? original : !collapsed.contains(key)
    }

    private func toggle(_ key: String, original: () -> Void) {
        guard selectedRole != nil else { original(); return }
        if !collapsed.insert(key).inserted { collapsed.remove(key) }
    }

    var body: some View {
        let venues = store.displaySnapshot.venues
        let index = SubmissionIndex(venues: venues, ieee: (ieee.displaySnapshot?.manuscripts ?? []) + (springer.displaySnapshot?.manuscripts ?? []) + publishers.displayPapers,
                                    elsevier: elsevier.papers, choices: choices.values, role: selectedRole)
        let totals = index.totals
        let showHistory=historyState.wrappedValue
        let feeds = PanelFeed.list(index,store,ieee,springer,elsevier,publishers)
        let visible = Set(feeds.filter { $0.showSection(filtered:index.filtering,showHistory:showHistory) }.map(\.id))
        let connections = PanelConnections(review:store,ieee:ieee,springer:springer,tracker:elsevier,publishers:publishers)
        let archiveCount = index.filtering ? 0 : feeds.reduce(0) { $0 + $1.historyCount }
        let history = !index.filtering && feeds.contains(where:\.historyOnly)
        // Filtering papers must not dismiss another account’s last update.
        let unfiltered = index.filtering ? SubmissionIndex(venues:venues,
            ieee:(ieee.displaySnapshot?.manuscripts ?? []) + (springer.displaySnapshot?.manuscripts ?? []) + publishers.displayPapers,
            elsevier:elsevier.papers,choices:choices.values) : index
        let updatesToShow = PanelFeed.updates(index.filtering ? PanelFeed.list(unfiltered,store,ieee,springer,elsevier,publishers) : feeds)
        let venueIDs = Set(venues.filter { index.filtering ? index.statistics($0).total > 0 : $0.count > 0 }.map(\.console))
        let openIDs = Set([conferencesExpanded ? "conference" : "", cmtExpanded ? "cmt" : "", journalsExpanded ? "ieee" : "",
                           springerExpanded ? "springer" : "", elsevierExpanded ? "elsevier" : ""]).union(openPublishers)
        let allExpanded = selectedRole == nil
            ? visible.isSubset(of:openIDs) && (visible.isDisjoint(with:["conference","cmt"]) || venueIDs.isSubset(of:store.expanded))
            : collapsed.isDisjoint(with:visible.union(venueIDs))
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Button {
                    minimize()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(accent)
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().interpolation(.high).scaledToFit()
                            .frame(width: 24, height: 24).accessibilityHidden(true)
                        ViewThatFits(in: .horizontal) {
                            Text("PaperDeck").font(.system(size: 21, weight: .bold)).fixedSize()
                            Text("PaperDeck").font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("最小化").help("最小化，显示缩略总览")
                Spacer(minLength: 0)
                UpdateControl(updates: updates)
                Button { platformState.wrappedValue.toggle() } label: {
                    Image(systemName: PanelConnections.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 21, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(accent).help("投稿平台 · 连接平台或查看同步详情")
                    .accessibilityLabel("管理投稿平台")
                    .popover(isPresented:platformState.projectedValue) {
                        VStack(alignment:.leading,spacing:8) {
                            Text("投稿平台").font(.headline)
                            ScrollView {
                                VStack(alignment:.leading,spacing:8) {
                                    ForEach(feeds) { feed in
                                        Divider()
                                        Button {
                                            platformState.wrappedValue=false
                                            connections.open(feed.id)
                                        } label: {
                                            HStack {
                                                Text(feed.name).bold()
                                                Spacer()
                                                Text(feed.id=="elsevier" ? "添加投稿 ＋" : feed.id=="scholarone" ? "选择期刊 ↗" : "打开官网 ↗").foregroundStyle(accent)
                                            }.contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        if feed.id == "cmt" && feed.timestamp == "尚未同步" && feed.priority == 2 {
                                            Text("Microsoft CMT · 在首选项添加账号，或登录后从 My Conferences 读取").font(.caption).foregroundStyle(.secondary)
                                        } else if let journal = publishers.stores.first(where:{ $0.login.portal.key == feed.id }),
                                           journal.displaySnapshot == nil && feed.priority == 2 {
                                            Text(feed.id == "scholarone" ? "按期刊登录，进入 Author → Submitted Manuscripts 读取" : feed.id == "bmj" ? "在官网输入稿号，或用 ORCID 查看跨期刊投稿历史" : "可在首选项保存账号自动登录，也可在官网登录").font(.caption).foregroundStyle(.secondary)
                                        } else {
                                            Text(SyncBadge(feed.name,feed.status,feed.timestamp).tooltip)
                                                .font(.caption).foregroundStyle(feed.priority==0 ? Color.orange : .secondary)
                                                .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                                        }
                                        if let journal = publishers.stores.first(where:{ $0.login.portal.key == feed.id }), journal.displaySnapshot != nil && !journal.login.enabled {
                                            Toggle("启动和定时刷新",isOn:Binding(get:{journal.automaticRefresh},set:{journal.automaticRefresh=$0}))
                                                .font(.caption).toggleStyle(.checkbox)
                                                .help("关闭后仅手动刷新，定时刷新仍遵循首选项中的总开关")
                                        }
                                    }
                                }
                            }.frame(height:min(425,CGFloat(feeds.count)*70))
                        }.padding(14).frame(width:300).preferredColorScheme(.dark)
                    }
                if !visible.isEmpty {
                    Button {
                        if selectedRole != nil {
                            collapsed = allExpanded ? venueIDs.union(visible) : []
                            return
                        }
                        if visible.contains("conference") { conferencesExpanded = !allExpanded }
                        if visible.contains("cmt") { cmtExpanded = !allExpanded }
                        if visible.contains("ieee") { journalsExpanded = !allExpanded }
                        for journal in publishers.stores where visible.contains(journal.login.portal.key) {
                            if allExpanded { openPublishers.remove(journal.login.portal.key) }
                            else { openPublishers.insert(journal.login.portal.key) }
                        }
                        if visible.contains("springer") { springerExpanded = !allExpanded }
                        if visible.contains("elsevier") { elsevierExpanded = !allExpanded }
                        if visible.contains("conference") || visible.contains("cmt") { store.expanded = allExpanded ? [] : venueIDs }
                    } label: {
                        Label(allExpanded ? "全部收起" : "全部展开",
                              systemImage: allExpanded ? "chevron.up.2" : "chevron.down.2")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 5)
                            .frame(height: 26)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
                Button {
                    if connections.canRefresh { connections.refresh() } else { platformState.wrappedValue=true }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold))
                        .frame(width: 28, height: 26)
                }.buttonStyle(.plain).disabled(AccountDeck.current?.busy == true || store.refreshing || ieee.refreshing || springer.refreshing || publishers.busy || elsevier.refreshing || updates.installing)
                    .help("刷新已连接的投稿来源").accessibilityLabel("刷新投稿状态")
            }
            AccountDeck.current?.picker
            HStack(spacing: 12) {
                PaperTotalBadge(total: totals.total)
                    .help("只统计在投和录用的稿件，不含历史记录")
                Text("\(totals.pending) 在投")
                Text("\(totals.accepted) 录用")
                if archiveCount > 0 {
                    Button { cleanHistory?(Set(index.historyItems.map(\.id))) } label: {
                        Label("历史 \(archiveCount)", systemImage:"trash").lineLimit(1)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .disabled(cleanHistory == nil)
                        .accessibilityLabel("清理无效稿件，历史 \(archiveCount) 篇")
                        .help("清理当前列表的划线历史稿件，可选择临时或永久删除")
                }
                if history {
                    Spacer(minLength:0)
                    Button(showHistory ? "隐藏历史平台" : "历史平台") { historyState.wrappedValue.toggle() }
                        .buttonStyle(.plain).font(.caption).help("查看只有历史记录的平台")
                }
                if selectedRole != nil {
                    Spacer(minLength: 0)
                    Button("清除筛选 ×") { select(nil) }.buttonStyle(.plain).font(.caption)
                }
            }.font(.subheadline.monospacedDigit()).foregroundStyle(accent)
            AuthorRoleLegend(rolesByPaper: index.roles, selected: selectedRole, choose: select)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Divider()
                        if visible.isEmpty && selectedRole == nil {
                            Button { platformState.wrappedValue=true } label: {
                                Label(connections.canRefresh ? "暂无在投或录用稿件 · 管理平台" : "连接投稿平台",
                                      systemImage: PanelConnections.symbol)
                            }
                                .buttonStyle(.plain).foregroundStyle(accent).padding(.vertical,10)
                        }
                        if let selectedRole, totals.total == 0 {
                            Text("暂无标记为\(selectedRole.label)的在投或录用论文")
                                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 12)
                        }
                        ForEach(feeds.filter { ($0.id=="conference" || $0.id=="cmt") && visible.contains($0.id) }) { feed in
                            conferenceSection(feed,index)
                        }
                        if visible.contains("ieee") {
                            JournalSection(compact: compactJournals.wrappedValue, index: index, store: ieee, expanded: expanded("ieee", journalsExpanded)) {
                                toggle("ieee") { journalsExpanded.toggle() }
                            }
                        }
                        if visible.contains("springer") {
                            JournalSection(compact: compactJournals.wrappedValue, index: index, store: springer, expanded: expanded("springer", springerExpanded)) {
                                toggle("springer") { springerExpanded.toggle() }
                            }
                        }
                        ForEach(publishers.stores, id:\.login.portal) { journal in
                            let key = journal.login.portal.key
                            if visible.contains(key) {
                                JournalSection(compact:compactJournals.wrappedValue,index:index,store:journal,
                                               expanded:expanded(key,openPublishers.contains(key))) {
                                    toggle(key) { openPublishers.formSymmetricDifference([key]) }
                                }
                            }
                        }
                        if visible.contains("elsevier") {
                            ElsevierSection(index: index, store: elsevier, expanded: expanded("elsevier", elsevierExpanded)) {
                                toggle("elsevier") { elsevierExpanded.toggle() }
                            }
                        }
                    }.padding(.horizontal, 2)
                        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { tableHeight.wrappedValue = $0 }
                }
                .onChange(of: selectedRole) { _, _ in collapsed.removeAll() }
                .id(selectedRole).frame(height: sizing.manual ? nil : min(tableHeight.wrappedValue, 268))
                .onReceive(elsevier.didImport) { entry in
                    select(nil)
                    elsevierExpanded = true
                    importedID.wrappedValue = entry.id
                }
                .onChange(of: importedID.wrappedValue) { _, id in
                    guard let id else { return }
                    if unfiltered.elsevierTotals.total == 0 { historyState.wrappedValue = true }
                    DispatchQueue.main.async {
                        proxy.scrollTo(id, anchor: .center)
                        importedID.wrappedValue = nil
                    }
                }
            }
            HStack(alignment: .center, spacing: 6) {
                if updatesToShow.isEmpty {
                    Spacer(minLength: 0)
                } else {
                    PlatformStatusBar(feeds: updatesToShow)
                }
                if ([store.login,ieee.login,springer.login]+publishers.stores.map(\.login)+(AccountDeck.current?.extraLogins ?? [])).contains(where: { $0.enabled && $0.needsLoginRepair }) {
                    Button("恢复自动登录") { Preferences.repairLogin(store,ieee,springer,additional:AccountDeck.current?.extraLogins ?? []) }
                        .buttonStyle(.plain).foregroundStyle(accent).font(.caption.bold())
                        .help("用 PaperDeck 的 App 密码重新绑定钥匙串，并重试失败的平台")
                }
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 16)
                    .overlay(PaperResizeGrip(onResize: onResize, onEnd: onResizeEnd))
                    .help("拖动以调整小组件宽高").accessibilityLabel("调整小组件宽高")
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: !sizing.manual)
            .onGeometryChange(for: Bool.self) { $0.size.width < 520 } action: { compactJournals.wrappedValue = $0 }
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { onHeightChange($0) }
            .background(Color(red: 0.082, green: 0.075, blue: 0.086))
            .foregroundStyle(.white).preferredColorScheme(.dark)
    }

    @ViewBuilder private func conferenceSection(_ feed: PanelFeed, _ index: SubmissionIndex) -> some View {
        let cmt=feed.id=="cmt"
        let isOpen=expanded(feed.id,cmt ? cmtExpanded : conferencesExpanded)
        HStack(spacing:4) {
            SourceDisclosure(title:"会议投稿",source:feed.name,
                             summary:PanelFeed.summary(active:feed.total,records:feed.records,filtered:index.filtering),
                             expanded:isOpen) {
                toggle(feed.id) {
                    if cmt { cmtExpanded.toggle() } else { conferencesExpanded.toggle() }
                }
            }
            Button { AccountDeck.current?.open(cmt ? .cmt : .openReview) } label: {
                Image(systemName:"arrow.up.right").frame(width:22,height:26).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent)
                .help("打开 \(feed.name) 官网").accessibilityLabel("打开 \(feed.name) 官网")
        }.font(.subheadline)
        Divider()
        if isOpen { conferenceTable(index,cmt:cmt) }
    }

    private func conferenceTable(_ index: SubmissionIndex, cmt:Bool) -> some View {
        let clock = ConferenceClock(conferenceZone, system: systemTimeZone)
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                TotalsRow(index: index, venue: nil, expanded: false, zoneLabel: clock.label)
                Color.clear.frame(width: 22, height: 1)
            }.font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .padding(.vertical, 3)
            ForEach(store.displaySnapshot.venues.filter { $0.isCMT == cmt && (selectedRole == nil ? $0.count > 0 : index.statistics($0).total > 0) }, id: \.console) { venue in
                let open = expanded(venue.console, store.expanded.contains(venue.console))
                let schedule = clock.forConsole(venue.console)
                let headingHeight: CGFloat = schedule == nil ? 26 : 22
                // Keep each button's hit area while grouping the two text lines.
                let headingInset: CGFloat = schedule == nil ? 0 : 7
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Button {
                            toggle(venue.console) {
                                if open { store.expanded.remove(venue.console) } else { store.expanded.insert(venue.console) }
                            }
                        } label: {
                            TotalsRow(index: index, venue: venue, expanded: open)
                                .padding(.top, headingInset)
                                .frame(minHeight: headingHeight)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel((open ? "收起 " : "展开 ") + venue.displayName)
                            .accessibilityValue("\(index.statistics(venue).pending) 在投，\(index.statistics(venue).accepted) 录用")
                        Link(destination: venue.url) {
                            Image(systemName: "arrow.up.right")
                                .padding(.top, headingInset)
                                .frame(width: 22, height: headingHeight)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(accent)
                            .accessibilityLabel("打开 " + venue.displayName + " 作者控制台")
                    }.font(.subheadline)
                    if let schedule {
                        ConferenceScheduleSubtitle(name: venue.displayName, schedule: schedule)
                    }
                }
                if open { PaperDetails(index: index, venue: venue).padding(.bottom, 5) }
            }
            Divider()
        }.padding(.leading, 14)
    }
}
