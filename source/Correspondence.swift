import AppKit

// Keep edits separate from synced portal data. An absent entry follows detection.
enum Correspondence {
    struct Item {
        let id: String
        let title: String
        let detail: String
        let active: Bool
        let detected: Bool
    }
    static let key="paperCorrespondenceEdits"
    static var edits:[String:Bool] {
        UserDefaults.standard.dictionary(forKey:key) as? [String:Bool] ?? [:]
    }
    static func resolve(_ roles:[AuthorRole], override:Bool?) -> [AuthorRole] {
        guard let override else { return roles }
        if !override { return roles.filter { $0 != .corresponding } }
        return roles.contains(.corresponding) ? roles : roles + [.corresponding]
    }
}

@MainActor
final class CorrespondenceSheet: NSObject, NSSearchFieldDelegate {
    private final class Document:NSView { override var isFlipped:Bool {true} }
    private let window=NSPanel(contentRect:NSRect(x:0,y:0,width:432,height:450),styleMask:[.titled],backing:.buffered,defer:false)
    private let search=NSSearchField()
    private let history=NSButton(checkboxWithTitle:"显示历史投稿",target:nil,action:nil)
    private let count=NSTextField(labelWithString:"")
    private let scroll=NSScrollView()
    private let list=Document()
    private let items:[Correspondence.Item]
    private var draft=Correspondence.edits
    private let rose=NSColor(srgbRed:1,green:0.65,blue:0.78,alpha:1)
    init(_ items:[Correspondence.Item]) {
        self.items=items.filter(\.active)+items.filter{!$0.active}
        super.init()
    }
    private func selected(_ item:Correspondence.Item)->Bool { draft[item.id] ?? item.detected }
    private func updateCount(){
        let n=items.filter{$0.active && selected($0)}.count
        count.stringValue="在投与录用中已选 \(n) 篇"
    }
    func present(on parent:NSWindow, saved:@escaping ()->Void) {
        window.title="自定义通讯规则"
        window.appearance=NSAppearance(named:.darkAqua)
        window.isReleasedWhenClosed=false
        let root=window.contentView!
        let heading=NSTextField(labelWithString:"勾选你担任通讯作者的论文")
        heading.font = .boldSystemFont(ofSize:15)
        heading.frame=NSRect(x:16,y:409,width:300,height:22)
        search.frame=NSRect(x:16,y:370,width:400,height:29)
        search.placeholderString="搜索标题、会议、期刊或稿号"
        search.delegate=self
        history.frame=NSRect(x:16,y:338,width:138,height:23)
        history.target=self;history.action=#selector(refresh)
        count.frame=NSRect(x:153,y:340,width:263,height:19)
        count.font = .systemFont(ofSize:12,weight:.medium)
        count.textColor=rose;count.alignment = .right
        scroll.frame=NSRect(x:16,y:60,width:400,height:270)
        scroll.hasVerticalScroller=true
        scroll.drawsBackground=false
        scroll.documentView=list
        let reset=NSButton(title:"恢复自动识别",target:self,action:#selector(resetAll))
        let cancel=NSButton(title:"取消",target:self,action:#selector(cancel))
        let save=NSButton(title:"保存标记",target:self,action:#selector(commit))
        reset.frame=NSRect(x:10,y:13,width:124,height:32)
        cancel.frame=NSRect(x:230,y:13,width:80,height:32)
        save.frame=NSRect(x:310,y:13,width:112,height:32)
        save.contentTintColor=rose;cancel.keyEquivalent="\u{1b}"
        save.keyEquivalent="\r"
        for view:NSView in [heading,search,history,count,scroll,reset,cancel,save] {root.addSubview(view)}
        window.initialFirstResponder=search
        refresh()
        parent.beginSheet(window) { [self] response in
            if response == .OK {
                UserDefaults.standard.set(draft,forKey:Correspondence.key)
                NotificationCenter.default.post(name:Notification.Name("PaperDeck.trackedNameChanged"),object:nil)
                saved()
            }
        }
    }
    func controlTextDidChange(_ obj:Notification){refresh()}
    @objc private func refresh() {
        list.subviews.forEach{$0.removeFromSuperview()}
        let q=search.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let rows=items.indices.filter { i in
            let item=items[i]
            return (history.state == .on || item.active) &&
                   (q.isEmpty || (item.title+" "+item.detail).localizedCaseInsensitiveContains(q))
        }
        let w=scroll.contentSize.width
        list.frame=NSRect(x:0,y:0,width:w,height:max(268,CGFloat(rows.count)*58))
        for (n,i) in rows.enumerated() {
            let item=items[i], y=CGFloat(n)*58
            let box=NSButton(checkboxWithTitle:item.title,target:self,action:#selector(toggle(_:)))
            box.tag=i
            box.state=selected(item) ? .on:.off
            box.frame=NSRect(x:0,y:y+5,width:w-10,height:24)
            box.cell?.lineBreakMode = .byTruncatingTail
            box.toolTip=item.title
            box.contentTintColor=rose
            let sub=NSTextField(labelWithString:item.detail+(item.active ? "" : " · 历史，不计入统计"))
            sub.font = .systemFont(ofSize:11);sub.textColor = .secondaryLabelColor
            sub.frame=NSRect(x:21,y:y+31,width:w-30,height:17)
            sub.lineBreakMode = .byTruncatingTail;sub.toolTip=sub.stringValue
            let divider=NSBox(frame:NSRect(x:0,y:y+56,width:w-8,height:1))
            divider.boxType = .separator
            for view:NSView in [box,sub,divider]{list.addSubview(view)}
        }
        if rows.isEmpty {
            let empty=NSTextField(labelWithString:items.isEmpty ? "同步投稿后，可在这里勾选论文" : "没有匹配的论文")
            empty.textColor = .secondaryLabelColor;empty.alignment = .center
            empty.frame=NSRect(x:0,y:114,width:w,height:24)
            list.addSubview(empty)
        }
        list.scroll(.zero)
        updateCount()
    }
    @objc private func toggle(_ sender:NSButton){
        let item=items[sender.tag], on=sender.state == .on
        draft[item.id] = on == item.detected ? nil : on
        updateCount()
    }
    @objc private func resetAll(){ draft.removeAll();refresh() }
    @objc private func cancel(){window.sheetParent?.endSheet(window,returnCode:.cancel)}
    @objc private func commit(){window.sheetParent?.endSheet(window,returnCode:.OK)}
}
