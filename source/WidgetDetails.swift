import SwiftUI

// The full list stays in PaperDeck. WidgetKit only gets the visible preview rows.
struct WidgetPapers {
    typealias Row = WidgetSnapshot.Row
    struct Item: Identifiable, Equatable {
        let id: String
        let row: Row
    }
    let items: [Item]
    var all: [Row] { items.map(\.row) }
    private(set) var notes = [String: String]()

    init(_ index: SubmissionIndex, venues: [Venue], journals: [IEEEManuscript], trackers: [ElsevierPaper]) {
        var papers = [(item: Item, date: Double)]()
        let clock = ConferenceClock(ConferenceClock.normalized(UserDefaults.standard.string(forKey: ConferenceClock.key)))
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        func stamp(_ time: Double?) -> String? {
            guard let time, time.isFinite, time > 0 else { return nil }
            return date.string(from: Date(timeIntervalSince1970: time))
        }
        func score(_ value: String?, _ maximum: Int?) -> String? {
            guard let value, value.contains(where: \.isNumber) else { return nil }
            if let maximum, !value.contains("/") { return "\(value)/\(maximum)" }
            return value
        }
        for venue in venues {
            let dates = clock.forConsole(venue.console)
            notes[venue.displayName] = dates?.note
            let schedule = dates.map {
                return "Rebuttal \($0.rebuttal) | Notification \($0.notification)"
                    .replacingOccurrences(of: #"\d{4}/"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: " → ", with: "→")
            }
            for paper in venue.papers ?? [] where !index.excluded(venue.attemptID(paper)) {
                let assessments = (paper.overallAssessments ?? []).compactMap { score($0, venue.overallAssessmentMaximum) }
                let row = Row(title: paper.title, venue: venue.displayName, number: "#"+paper.number,
                              status: paper.status.label,
                              accepted: paper.status == .accepted, conference: true,
                              rating: score(paper.averageRating, venue.ratingMaximum),
                              assessment: assessments.isEmpty ? nil : assessments.joined(separator: " · "),
                              source: venue.platform, submitted: stamp(paper.submittedAt),
                              roles: index.resolved(venue.attemptID(paper),paper.authorRoles).map(\.rawValue),
                              schedule: schedule, zone: schedule == nil ? nil : (venue.isARR ? "时区未注明" : clock.label),
                              venueCount: index.statistics(venue).total, sourceCount: venue.isCMT ? index.cmtTotals.total : index.openReviewTotals.total)
                papers.append((Item(id: venue.attemptID(paper), row: row), paper.submittedAt ?? 0))
            }
        }
        for paper in journals where !index.excluded(paper.attemptID) {
            let row = Row(title: paper.title, venue: paper.publication.isEmpty ? paper.source : paper.publication,
                          number: paper.displayNumber, status: paper.status, accepted: paper.category == .accepted,
                          conference: false, rating: nil, assessment: nil,
                          source: paper.source, submitted: paper.source=="ScholarOne" ? paper.submittedDay : stamp(paper.submittedAt),
                          roles: index.resolved(paper.attemptID,paper.authorRoles).map(\.rawValue),
                          sourceCount: index.journalTotals(paper.source).total,
                          retained: paper.retained,elsevier:paper.scholarProgress,
                          reviewVersion:paper.reviewVersion.isEmpty ? nil:paper.reviewVersion)
            papers.append((Item(id: paper.attemptID, row: row), paper.submittedAt ?? 0))
        }
        for paper in trackers where !index.excluded(paper.attemptID) {
            let row = Row(title: paper.title, venue: paper.publication.isEmpty ? "Elsevier" : paper.publication,
                          number: paper.number, status: paper.status, accepted: paper.category == .accepted,
                          conference: false, rating: nil, assessment: nil,
                          source: "Elsevier", submitted: ElsevierPaper.calendarDay(paper.submittedOn),
                          roles: index.resolved(paper.attemptID,paper.authorRoles).map(\.rawValue),
                          sourceCount: index.elsevierTotals.total, elsevier:paper.progress)
            papers.append((Item(id: paper.attemptID, row: row), paper.submissionDate?.timeIntervalSince1970 ?? 0))
        }
        items = papers.sorted { $0.date > $1.date }.map(\.item)
    }

    func preview(selection: WidgetSelection = WidgetSelection()) -> WidgetSnapshot.Preview {
        let chosen: [Row]
        if selection.ids.isEmpty {
            let conferences = all.filter(\.conference).sorted { $0.hasScores && !$1.hasScores }
            let journals = all.filter { !$0.conference }
            var automatic = [Row]()
            for i in 0..<WidgetSnapshot.Preview.capacity {
                for group in [conferences, journals] where group.indices.contains(i) {
                    automatic.append(group[i])
                }
            }
            chosen = Array(automatic.prefix(WidgetSnapshot.Preview.capacity))
        } else {
            // Never replace a user's picks with unrelated submissions during partial refreshes.
            chosen = selection.selected(in: items).map(\.row)
        }
        let rows = chosen.map { item in
            var row = item
            row.title = String(row.title.prefix(110))
            row.venue = row.shortVenue
            row.number = String(row.number.prefix(36))
            row.status = String(row.status.prefix(60))
            return row
        }
        return .init(rows: rows, manual: selection.ids.isEmpty ? nil : true, listCount: items.count)
    }
}

extension WidgetSnapshot.Row {
    var shortVenue: String {
        let short = CompactVenue.shortName(venue, conference: conference)
        return conference && short.hasPrefix("ARR ") ? "ACL " + short : short
    }
}

@MainActor
final class WidgetPaperList: ObservableObject {
    var removeSubmission: RemoveSubmission?
    @Published var items = [WidgetPapers.Item]()
    var rows: [WidgetSnapshot.Row] { items.map(\.row) }
    @Published var selection = WidgetSelection.load()
    @Published var choosing = false
    @Published var draft = WidgetSelection()
    @Published var query = ""

    func forget(_ id: String, defaults: UserDefaults = .standard) {
        if draft.ids.contains(id) { draft.toggle(id) }
        if selection.ids.contains(id) {
            selection.toggle(id)
            selection.save(to: defaults)
        }
    }

    func beginChoosing() {
        guard !choosing else { return }
        query = ""
        draft = selection
        choosing = true
    }

    func applySelection() {
        draft.save()
        selection = draft
        choosing = false
    }

    @Published var notes = [String: String]()
    @Published var collapsed = Set<String>()
    @Published var category = 0
    @Published var search = ""
    private var panel: NSPanel?
    var isVisible: Bool { panel?.isVisible == true }

    func show() {
        if choosing {
            NSApp.activate(ignoringOtherApps: true)
            panel?.attachedSheet?.makeKeyAndOrderFront(nil)
            return
        }
        collapsed.removeAll()
        category = 0
        search = ""
        if panel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 580),
                                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.title = "PaperDeck · 投稿明细"
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.contentMinSize = NSSize(width: 360, height: 280)
            panel.contentView = NSHostingView(rootView: PaperListView(list: self).modifier(ReadingScale())
                .environment(\.removeSubmission, removeSubmission))
            panel.center()
            self.panel = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func clear() {
        panel?.close()
        panel = nil
        search = ""
        items = []
        choosing = false
        notes = [:]
    }
}

private struct PaperListView: View {
    @ObservedObject var list: WidgetPaperList
    var body: some View {
        let matches = list.rows.filter { row in
            (list.category == 0 || row.conference == (list.category == 1)) &&
            (list.search.isEmpty || [row.title, row.number, row.venue, row.shortVenue, row.status, row.platform, row.accepted ? "录用" : "待定"].contains { $0.localizedCaseInsensitiveContains(list.search) })
        }
        VStack(spacing: 12) {
            HStack {
                Picker("", selection: $list.category) {
                    Text("全部").tag(0)
                    Text("会议").tag(1)
                    Text("期刊").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 180)
                Spacer()
                Text("\(matches.count) 篇").foregroundStyle(.secondary).fixedSize()
                Button(action: list.beginChoosing) {
                    Label("选择展示稿件", systemImage: "checklist")
                }.foregroundStyle(PaperInk.rose).fixedSize()
                    .help("选择通知中心的「投稿明细」要展示的论文")
            }
            TextField("搜索标题、会议、期刊、稿号或状态", text: $list.search).textFieldStyle(.roundedBorder)
            if matches.isEmpty {
                Spacer()
                Text(list.rows.isEmpty ? "暂无投稿明细" : "没有符合条件的稿件").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(PaperSection.make(matches)) { section in
                            groupCard(section)
                        }
                    }.padding(.trailing, 6)
                }
            }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red:0.04, green:0.035, blue:0.04))
            .sheet(isPresented: $list.choosing) { WidgetSelectionSheet(list: list) }
            .onChange(of: list.search) { _,_ in list.collapsed.removeAll() }
            .onChange(of: list.category) { _,_ in list.collapsed.removeAll() }
    }

    private func toggle(_ key: String) {
        if !list.collapsed.insert(key).inserted { list.collapsed.remove(key) }
    }

    private func groupCard(_ section: PaperSection) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        let folded = list.collapsed.contains(section.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(section.id) } label: {
                PaperGroupLabel(name: section.conference ? "会议投稿" : "期刊投稿", subtitle: section.id,
                                count: section.count, platform: true, collapsed: folded)
                    .padding(.horizontal, 12).padding(.vertical, 9).background(PaperInk.header)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !folded {
                ForEach(section.groups) { group in
                    if section.conference, let row = group.rows.first {
                        rule
                        ConferenceLabel(row: row, count: group.rows.count, note: list.notes[group.id],
                                        folded: list.collapsed.contains(group.id)) { toggle(group.id) }
                    }
                    if !section.conference || !list.collapsed.contains(group.id) {
                        ForEach(group.rows.indices, id: \.self) { i in
                            rule
                            let row = group.rows[i]
                            PaperDetailRow(row: row).textSelection(.enabled)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .contentShape(Rectangle())
                                .contextMenu {
                                    // Preview rows have no private IDs. Never guess when two rows look identical.
                                    let matches = list.items.filter { $0.row == row }
                                    if matches.count == 1 {
                                        SubmissionRemovalMenu(id: matches[0].id, reference: row.venue + " · " + row.number,
                                                              manual: row.platform == "Elsevier")
                                    }
                                }
                        }
                    }
                }
            }
        }.foregroundStyle(.white).background(PaperInk.base).clipShape(shape)
            .overlay(shape.strokeBorder(PaperInk.rule, lineWidth: 0.7).allowsHitTesting(false))
    }
    private var rule: some View { Rectangle().fill(PaperInk.rule).frame(height: 0.6) }
}

private struct ConferenceLabel: View {
    let row: WidgetSnapshot.Row
    let count: Int
    let note: String?
    let folded: Bool
    let toggle: () -> Void
    private let info = State(initialValue: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button(action: toggle) {
                PaperGroupLabel(name: row.shortVenue, subtitle: row.zone, count: count, platform: false, collapsed: folded)
            }.buttonStyle(.plain)
            if let schedule = row.schedule {
                HStack(spacing: 5) {
                    Text(verbatim: schedule).font(.system(size: 11, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.78).foregroundStyle(PaperInk.muted)
                    Spacer(minLength: 0)
                    if let note {
                        Button { info.wrappedValue.toggle() } label: {
                            Image(systemName: "info.circle").foregroundStyle(PaperInk.rose)
                        }.buttonStyle(.plain).accessibilityLabel("查看日程说明")
                            .popover(isPresented: info.projectedValue) {
                                Text(verbatim: schedule + "\n" + note).frame(width: 280, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true).padding()
                            }
                    }
                }
            }
        }.padding(.horizontal, 14).padding(.vertical, 7)
    }
}
