import SwiftUI

// Keep stable attempt identifiers in the host's preferences only. The extension
// receives the requested rows in display order, never the full list or IDs.
struct WidgetSelection: Equatable {
    private static let key = "notificationWidgetPaperIDs"
    static let limit = WidgetSnapshot.Preview.capacity
    private(set) var ids: [String] = []

    init(_ saved: [String] = []) {
        for id in saved where !id.isEmpty && ids.count < Self.limit && !ids.contains(id) {
            ids.append(id)
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(defaults.stringArray(forKey: key) ?? [])
    }

    func save(to defaults: UserDefaults = .standard) {
        if ids.isEmpty { defaults.removeObject(forKey: Self.key) }
        else { defaults.set(ids, forKey: Self.key) }
    }

    func selected(in items: [WidgetPapers.Item]) -> [WidgetPapers.Item] {
        ids.compactMap { id in items.first { $0.id == id } }
    }

    mutating func toggle(_ id: String) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) }
        else if ids.count < Self.limit { ids.append(id) }
    }

    mutating func move(_ id: String, by delta: Int) {
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + delta) else { return }
        ids.swapAt(i, i + delta)
    }
}

struct WidgetSelectionSheet: View {
    @ObservedObject var list: WidgetPaperList
    private var ids: [String] { list.draft.ids }
    private var matches: [WidgetPapers.Item] {
        let query = list.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return list.items.filter { item in
            let row = item.row
            return query.isEmpty || [row.title, row.venue, row.shortVenue, row.number, row.platform]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("选择展示稿件").font(.title2.bold())
                Spacer()
                Text(ids.isEmpty ? "自动展示" : "已选 \(ids.count) / \(WidgetSelection.limit)")
                    .font(.callout.bold()).foregroundStyle(PaperInk.rose)
            }
            Text("通知中心 · 中号展示前 2 篇，大号最多 5 篇。用上下箭头调整顺序。")
                .font(.callout).foregroundStyle(PaperInk.muted)
            if ids.isEmpty {
                Text("当前自动展示。勾选后，小组件只显示你选中的稿件。")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(PaperInk.header, in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 3) {
                    ForEach(ids, id: \.self) { id in
                        if let index = ids.firstIndex(of: id) { chosen(id, index) }
                    }
                }.padding(8).background(PaperInk.header, in: RoundedRectangle(cornerRadius: 9))
            }
            TextField("搜索标题、会议、期刊或稿号", text: $list.query).textFieldStyle(.roundedBorder)
            let visible = matches
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if visible.isEmpty {
                        Text(list.items.isEmpty ? "暂无在投或录用稿件" : "没有符合条件的稿件")
                            .foregroundStyle(.secondary).padding()
                    }
                    ForEach(visible) { item in
                        candidate(item)
                        Divider()
                    }
                }.padding(.trailing, 6)
            }
            Divider()
            HStack {
                Button("恢复自动展示") { list.draft = WidgetSelection() }.disabled(ids.isEmpty)
                Spacer()
                Button("取消") { list.choosing = false }.keyboardShortcut(.cancelAction)
                Button("保存", action: list.applySelection).keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }.padding(18).frame(width: 504, height: 556)
            .background(PaperInk.base).tint(PaperInk.rose)
    }

    private func chosen(_ id: String, _ index: Int) -> some View {
        let row = list.items.first { $0.id == id }?.row
        return HStack(spacing: 6) {
            Text("\(index + 1)").font(.callout.bold().monospacedDigit())
                .foregroundStyle(PaperInk.rose).frame(width: 16)
            if let row {
                Text(verbatim: row.shortVenue + " · " + row.number).font(.caption).foregroundStyle(PaperInk.muted)
                    .lineLimit(1).frame(maxWidth: 144, alignment: .leading)
                Text(verbatim: row.title).lineLimit(1).help(row.title)
            } else {
                Text("暂未同步，已保留位置").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { list.draft.move(id, by: -1) } label: {
                Image(systemName: "arrow.up").frame(width: 20, height: 21)
            }.disabled(index == 0).accessibilityLabel("上移第 \(index + 1) 篇")
            Button { list.draft.move(id, by: 1) } label: {
                Image(systemName: "arrow.down").frame(width: 20, height: 21)
            }.disabled(index + 1 == ids.count).accessibilityLabel("下移第 \(index + 1) 篇")
            Button { list.draft.toggle(id) } label: {
                Image(systemName: "xmark.circle").frame(width: 20, height: 21)
            }.accessibilityLabel("取消选择第 \(index + 1) 篇")
        }.buttonStyle(.borderless)
    }

    private func candidate(_ item: WidgetPapers.Item) -> some View {
        let checked = ids.contains(item.id)
        let row = item.row
        return Toggle(isOn: Binding(get: { list.draft.ids.contains(item.id) }, set: { on in
            if on != list.draft.ids.contains(item.id) { list.draft.toggle(item.id) }
        })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: row.title).lineLimit(2).font(.body.weight(.medium)).help(row.title)
                Text(verbatim: [row.shortVenue, row.number, row.status].joined(separator: " · "))
                    .font(.caption).lineLimit(1).foregroundStyle(PaperInk.muted)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.toggleStyle(.checkbox).padding(.vertical, 7)
            .disabled(!checked && ids.count >= WidgetSelection.limit)
    }
}
