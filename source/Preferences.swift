import AppKit

@MainActor
final class Preferences: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    @MainActor private final class Row {
        let login: PortalLogin
        var original: AccountSecret?
        var displayName:String?
        var masked=false
        var known:Bool {original != nil || displayName != nil}
        var usernameChanged:Bool {user.stringValue != (original?.account ?? displayName ?? "")}
        let fields=NSView()
        let user = EntryField()
        let password: PasswordEntry
        let automatic = NSButton(checkboxWithTitle:"启动刷新",target:nil,action:nil)
        let remove = NSButton(title:"删除",target:nil,action:nil)
        let title = NSTextField(labelWithString:"")
        var deleting = false
        var selected: Bool { automatic.state == .on }
        var changed: Bool {
            return deleting || usernameChanged ||
            !password.stringValue.utf8.elementsEqual((original?.password ?? "").utf8) ||
            selected != (!known || login.enabled)
        }
        @MainActor init(_ login:PortalLogin, saved:AccountSecret?, area:NSView, y:CGFloat, owner:Preferences) {
            self.login=login
            original=saved
            let name=login.portal.rawValue
            fields.frame=NSRect(x:0,y:y-2,width:412,height:63)
            area.addSubview(fields)
            password=PasswordEntry(name:name,y:2,area:fields)
            title.frame=NSRect(x:0,y:y+67,width:215,height:22)
            title.font = .boldSystemFont(ofSize:13)
            automatic.frame=NSRect(x:235,y:y+66,width:100,height:25)
            automatic.state = original == nil || login.enabled ? .on : .off
            automatic.target=owner
            automatic.action=#selector(Preferences.mark)
            automatic.setAccessibilityLabel(name+" 启动刷新")
            remove.frame=NSRect(x:340,y:y+64,width:74,height:28)
            remove.target=owner
            remove.action=#selector(Preferences.toggleDeletion(_:))
            remove.setAccessibilityLabel("删除 "+name+" 登录信息")
            user.frame=NSRect(x:0,y:35,width:408,height:26)
            user.placeholderString=name+" 账号或邮箱"
            user.setAccessibilityLabel(name+" 账号")
            user.stringValue=original?.account ?? ""
            user.delegate=owner
            password.stringValue=original?.password ?? ""
            password.onEdit={ [weak owner] in owner?.mark() }
            for view:NSView in [title,automatic,remove] { area.addSubview(view) }
            fields.addSubview(user)
            Editing.addPaste(user,to:fields)
            update()
        }
        func protect(_ name:String?,owner:Preferences) {
            displayName=name
            masked=true
            user.stringValue=name ?? ""
            automatic.state = !known || login.enabled ? .on : .off
            password.protect(known || login.enabled) { [weak owner,weak self] action in
                guard let owner,let self,!self.deleting else {return}
                owner.authorize { [weak self] in self?.password.perform(action) }
            }
            update()
        }
        func unlock(_ record:AccountSecret?) {
            let edited=usernameChanged
            original=record
            masked=false
            displayName=nil
            if !edited {user.stringValue=record?.account ?? ""}
            automatic.state = !known || login.enabled ? .on : .off
            password.unlock(usernameChanged ? "" : record?.password ?? "")
        }
        func update() {
            remove.isHidden = !known
            let state = deleting ? "待删除" : login.limited ? "官网限流" : changed ? "未保存" :
                !known ? (masked && login.enabled ? "待同步" : "未填写") : login.paused && selected ? "已保存 · 待验证" : "已保存"
            title.stringValue=login.portal.rawValue+"   "+state
            remove.title=deleting ? "撤销" : "删除"
            automatic.isEnabled = !deleting && !masked
            user.isEnabled = !deleting
            password.active.isEnabled = !deleting
            password.eye.isEnabled = !deleting
        }
        @MainActor func draft() throws -> AccountSecret? {
            if deleting { return nil }
            let name=user.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            if name.isEmpty && password.stringValue.isEmpty && original == nil { return nil }
            guard !name.isEmpty && !password.stringValue.isEmpty else {
                throw SubmissionReadError("请补全 "+login.portal.rawValue+" 账号和密码。要移除记录，请点「删除」。")
            }
            if let original, name != original.account, password.stringValue == original.password {
                throw SubmissionReadError("账号已变更，请填写新账号的密码。")
            }
            return AccountSecret(account:name,password:password.stringValue)
        }
    }

    private final class AccountPanel:NSPanel {
        var save: (() -> Void)?
        override func performKeyEquivalent(with event:NSEvent) -> Bool {
            if event.modifierFlags.intersection([.shift,.option,.command,.control]) == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "s": save?(); return true
                case "w": performClose(nil); return true
                default: break
                }
            }
            return super.performKeyEquivalent(with:event)
        }
    }
    private let panel = AccountPanel(contentRect:.zero,styleMask:[.titled,.closable],backing:.buffered,defer:false)
    private let hint = NSTextField(labelWithString:"")
    private let initialZone = ConferenceClock.normalized(UserDefaults.standard.string(forKey: ConferenceClock.key))
    private let zonePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private var selectedZone: String { zonePicker.selectedItem?.representedObject as? String ?? initialZone }
    private let author = EntryField()
    private var papers:()->[Correspondence.Item] = {[]}
    private let ruleButton=NSButton(title:"自定义通讯规则",target:nil,action:nil)
    private let ruleSummary=NSTextField(labelWithString:"")
    private let initialName = AuthorRole.trackedNames
    private var rows = [Row]()
    private let review: PaperStore
    private let ieee: IEEEStore
    private let springer: IEEEStore
    private static var current:Preferences?
    private static var repairing=false
    private var vault:AccountVault?
    private let accountArea=NSView(frame:NSRect(x:0,y:0,width:408,height:404))
    private let manage=NSButton(title:"查看或修改账号…",target:nil,action:nil)
    private let accountNote=NSTextField(labelWithString:"解锁后可设置钥匙串自动登录。")
    private var locked:Bool {rows.isEmpty}
    private var masked:Bool {rows.first?.masked == true}
    static var inUse:Bool { current != nil }
    static var editingSecrets:Bool {
        if repairing {return true}
        guard let p=current else {return false}
        return p.saving || (!p.locked && (p.vault != nil || p.rows.contains { $0.changed }))
    }
    static var blocksUpdate:Bool {
        if repairing {return true}
        guard let p=current else {return false}
        return editingSecrets || p.dirty || p.panel.attachedSheet != nil
    }
    private let alerts=NSButton(checkboxWithTitle:"投稿状态变化时发送桌面通知",target:nil,action:nil)
    private let initialAlerts=SubmissionAlerts.enabled
    private let hourly=NSButton(checkboxWithTitle:"每小时后台刷新投稿",target:nil,action:nil)
    private let install=NSButton(checkboxWithTitle:"自动安装软件更新",target:nil,action:nil)
    private let initialHourly=SubmissionClock.enabled(UserDefaults.standard)
    private let initialInstall=(UserDefaults.standard.object(forKey:"installUpdates") as? Bool) ?? true
    private var automationChanged:Bool {
        (alerts.state == .on) != initialAlerts || (hourly.state == .on) != initialHourly || (install.state == .on) != initialInstall
    }
    private var initiallyRemembered=true
    private var saving=false
    private var finished=false
    private let remember=NSButton(checkboxWithTitle:"加密保存账号",target:nil,action:nil)
    private let device=NSButton(checkboxWithTitle:"钥匙串自动登录",target:nil,action:nil)
    private let initialDevice=MacAutoLogin.configured
    private var useDevice:Bool { remember.state == .on && device.state == .on }
    private static let deviceChoice="keychainAutoLoginSelection"
    private var initialSelection=false
    private var deviceChanged:Bool { useDevice != initialSelection }
    nonisolated private static func updateDevice(_ accounts:AccountVault.Accounts, enabled:[Bool], vault:AccountVault?, requested:Bool) -> Bool {
        let selected=AccountVault.Accounts(review:requested && enabled[0] ? accounts.review:nil,
                                           ieee:requested && enabled[1] ? accounts.ieee:nil,
                                           springer:requested && enabled[2] ? accounts.springer:nil)
        do {
            try MacAutoLogin.replace(selected,vault:vault,at:AccountVault.location)
            return true
        } catch {return false}
    }
    private let changeButton=NSButton(title:"改 App 密码",target:nil,action:nil)
    private let storageHint=NSTextField(labelWithString:"")
    private let save=NSButton(title:"保存",target:nil,action:nil)
    private let cancel=NSButton(title:"取消",target:nil,action:nil)
    private var dirty:Bool {
        automationChanged || selectedZone != initialZone || author.stringValue != initialName || rows.contains { $0.changed } ||
        (remember.state == .on) != initiallyRemembered || deviceChanged
    }
    private init(_ review:PaperStore,_ ieee:IEEEStore,_ springer:IEEEStore) { self.review=review; self.ieee=ieee; self.springer=springer; super.init() }

    // A website session and permission to view stored passwords are independent.
    static func startup(_ review:PaperStore,_ ieee:IEEEStore,_ springer:IEEEStore) {
        if review.login.enabled && !review.login.paused && !review.login.limited { review.refresh(quiet:true) }
        if ieee.login.enabled && !ieee.login.paused && !ieee.login.limited { ieee.refresh(quiet:true) }
        if springer.login.enabled && !springer.login.paused && !springer.login.limited { springer.refresh(quiet:true) }
    }

    static func repairLogin(_ review:PaperStore,_ ieee:IEEEStore,_ springer:IEEEStore, migrate:Bool = false) {
        guard !repairing, MacAutoLogin.unlocked, MacAutoLogin.configured,
              UserDefaults.standard.object(forKey:deviceChoice) as? Bool != false else {return}
        NSApp.activate(ignoringOtherApps:true)
        if let current { current.panel.makeKeyAndOrderFront(nil);return }
        let logins=[review.login,ieee.login,springer.login]
        let retry=logins.filter { $0.enabled && ($0.needsLoginRepair || (migrate && $0.portal == .ieee)) }
        guard !retry.isEmpty else {return}
        repairing=true
        guard let password=prompt(.repair) else {repairing=false;return}
        let enabled=Set(logins.filter(\.enabled).map(\.portal))
        let file=AccountVault.location
        Task { @MainActor in
            defer {repairing=false}
            do {
                try await Task.detached(priority:.userInitiated) {
                    try MacAutoLogin.restore(password:password, enabled:enabled, at:file)
                }.value
                for login in retry where login.canSignIn && MacAutoLogin.unlocked {
                    switch login.portal {
                    case .ieee: if !ieee.refreshing {ieee.refresh(quiet:true)}
                    case .openReview: if !review.refreshing {review.refresh(quiet:true)}
                    case .springer: if !springer.refreshing {springer.refresh(quiet:true)}
                    case .taylor, .wiley: break // These use the official website session only.
                    }
                }
            } catch {
                NSAlert(error:error).runModal()
            }
        }
    }
    static func show(_ review:PaperStore,_ ieee:IEEEStore,_ springer:IEEEStore, papers:@escaping ()->[Correspondence.Item] = {[]}) {
        guard !repairing else {return}
        NSApp.activate(ignoringOtherApps:true)
        if let current { current.panel.makeKeyAndOrderFront(nil); return }
        let prefs=Preferences(review,ieee,springer)
        prefs.papers=papers
        current=prefs
        prefs.present()
    }

    @objc private func editAccounts(){
        guard locked,!saving,!finished,panel.attachedSheet==nil else {return}
        panel.makeFirstResponder(nil)
        let file=AccountVault.location
        manage.isEnabled=false
        accountNote.stringValue="正在读取本机账号名称…"
        Task { @MainActor in
            let names=await Task.detached(priority:.userInitiated) { MacAutoLogin.displayNames(at:file) }.value
            guard !finished,Self.current === self,locked,!saving else {return}
            configureRows(.init())
            for (row,name) in zip(rows,[names?.review,names?.ieee,names?.springer]) {
                row.protect(name,owner:self)
            }
            manage.isHidden=true
            accountNote.isHidden=true
            accountArea.isHidden=false
            resizeEditor(collapsed:false)
            mark()
            panel.makeFirstResponder(nil)
        }
    }

    // The masked view holds names only. Never put a saved password or a
    // dummy password into any field or field editor before authentication.
    private func authorize(_ completion:@escaping ()->Void) {
        guard masked,!saving,!finished,panel.attachedSheet==nil else {return}
        panel.makeFirstResponder(nil)
        guard let text=Self.prompt(.unlock) else {return}
        setBusy(true)
        let file=AccountVault.location
        Task { @MainActor in
            do {
                let (key,accounts)=try await Task.detached(priority:.userInitiated) {
                    try AccountVault.unlock(text,at:file)
                }.value
                guard !finished,Self.current === self else {return}
                vault=key
                for (row,record) in zip(rows,[accounts.review,accounts.ieee,accounts.springer]) {
                    row.unlock(record)
                }
                setBusy(false)
                completion()
            } catch {
                setBusy(false)
                hint.textColor = .systemRed
                hint.stringValue="解锁失败，账号未改动"
                NSAlert(error:error).runModal()
            }
        }
    }
    private func configureRows(_ accounts:AccountVault.Accounts){
        rows=[Row(review.login,saved:accounts.review,area:accountArea,y:308,owner:self),
              Row(ieee.login,saved:accounts.ieee,area:accountArea,y:199,owner:self),
              Row(springer.login,saved:accounts.springer,area:accountArea,y:90,owner:self)]
    }
    private let general=NSView()
    private var fullHeight:CGFloat=0
    private func resizeEditor(collapsed:Bool){
        let delta:CGFloat=collapsed ? 331:0
        general.frame.origin.y=465-delta
        panel.setContentSize(NSSize(width:448,height:fullHeight-delta))
        panel.center()
    }

    private enum PasswordAction { case unlock, setup, change, repair }

    private static func prompt(_ action:PasswordAction) -> String? {
        let new = action == .setup || action == .change
        let changing = action == .change
        let alert=NSAlert()
        alert.messageText=new ? "设置 PaperDeck 的 App 密码" : "查看或修改密码"
        alert.informativeText=new ? "至少 \(AccountVault.minimumPasswordLength) 个字符，建议使用更长的独立密码。请妥善保管，忘记后无法恢复已加密的账号。" :
            "请输入 PaperDeck 的 App 密码。关闭首选项后，密码会重新锁定。"
        if action == .repair {
            alert.messageText="恢复自动登录"
            alert.informativeText="输入一次 PaperDeck 的 App 密码，为已开启启动刷新的账号重新绑定本机钥匙串并重试。无需填写网站密码。"
        }
        if changing {
            alert.messageText="修改 PaperDeck 的 App 密码"
            alert.informativeText="新密码至少 \(AccountVault.minimumPasswordLength) 个字符。保存后立即生效，其他未保存的设置不受影响。"
        }
        let area=NSView(frame:NSRect(x:0,y:0,width:315,height:new ? 62 : 26))
        let first=SecretField(frame:NSRect(x:0,y:new ? 34 : 0,width:315,height:26))
        let again=SecretField(frame:NSRect(x:0,y:0,width:315,height:26))
        first.placeholderString=changing ? "新 App 密码" : "PaperDeck 的 App 密码"
        again.placeholderString=changing ? "再次输入新 App 密码" : "再次输入 App 密码"
        first.setAccessibilityLabel(first.placeholderString)
        again.setAccessibilityLabel(again.placeholderString)
        area.addSubview(first)
        if new { area.addSubview(again);first.nextKeyView=again }
        defer { first.stringValue="";again.stringValue="" }
        alert.accessoryView=area
        alert.addButton(withTitle:action == .repair ? "恢复并刷新" : changing ? "保存新密码" : new ? "确认" : "解锁")
        alert.addButton(withTitle:"取消")
        alert.window.initialFirstResponder=first
        while alert.runModal() == .alertFirstButtonReturn {
            if new && !AccountVault.acceptsNewPassword(first.stringValue) {
                alert.informativeText="请设置至少 \(AccountVault.minimumPasswordLength) 个字符的 App 密码。"
            } else if new && !first.stringValue.utf8.elementsEqual(again.stringValue.utf8) {
                alert.informativeText="两次输入不一致，请重新输入。"
            } else if !first.stringValue.isEmpty { return first.stringValue }
            else { alert.informativeText="请输入 PaperDeck 的 App 密码。" }
        }
        return nil
    }

    private func present() {
        let first = !UserDefaults.standard.bool(forKey:"accountSetup12")
        let area=general
        area.frame=NSRect(x:20,y:171,width:408,height:298)
        let protectedFile=FileManager.default.fileExists(atPath:AccountVault.location.path)
        accountArea.frame.origin=NSPoint(x:20,y:62)
        accountArea.isHidden=protectedFile
        remember.frame=NSRect(x:0,y:30,width:135,height:24)
        remember.toolTip="用 App 密码加密保存账号，关闭首选项后重新锁定。"
        device.frame=NSRect(x:137,y:30,width:161,height:24)
        // Previously saved accounts keep their original consent. Only new
        // accounts start checked, and no key is created before an explicit save.
        initiallyRemembered = protectedFile || !UserDefaults.standard.bool(forKey:"sessionOnlyLogin")
        let previousChoice=UserDefaults.standard.object(forKey:Self.deviceChoice) as? Bool
        initialSelection=initiallyRemembered && (previousChoice ?? (initialDevice || !protectedFile))
        device.state=initialSelection ? .on : .off
        device.target=self
        device.action=#selector(mark)
        device.toolTip="只为勾选启动刷新的账号启用。Mac 解锁后，会话过期时自动登录。"
        accountNote.stringValue="查看账号无需验证。显示或修改密码时需输入 App 密码。"
        remember.state=initiallyRemembered ? .on : .off
        remember.target=self
        remember.action=#selector(mark)
        changeButton.frame=NSRect(x:307,y:27,width:104,height:28)
        changeButton.target=self
        changeButton.action=#selector(changePassword)
        storageHint.frame=NSRect(x:2,y:6,width:405,height:19)
        storageHint.font = .systemFont(ofSize:11)
        storageHint.textColor = .secondaryLabelColor
        for view:NSView in [remember,device,changeButton,storageHint] { accountArea.addSubview(view) }
        author.stringValue=initialName
        let label=NSTextField(labelWithString:"跟踪的作者姓名")
        label.font = .boldSystemFont(ofSize:13)
        label.frame=NSRect(x:0,y:375,width:115,height:21)
        let aliases=NSTextField(labelWithString:"多个署名可用逗号分隔")
        aliases.font = .systemFont(ofSize:11)
        aliases.textColor = .secondaryLabelColor
        aliases.frame=NSRect(x:119,y:376,width:275,height:18)
        area.addSubview(label)
        area.addSubview(aliases)
        author.frame=NSRect(x:0,y:342,width:408,height:26)
        author.placeholderString="请填写你的名字"
        author.setAccessibilityLabel("跟踪的作者姓名")
        author.delegate=self
        area.addSubview(author)
        Editing.addPaste(author,to:area)
        ruleButton.target=self
        ruleButton.action=#selector(editCorrespondence)
        ruleButton.frame=NSRect(x:-6,y:298,width:148,height:34)
        ruleButton.contentTintColor=NSColor(srgbRed:1,green:0.65,blue:0.78,alpha:1)
        ruleSummary.font = .systemFont(ofSize:12)
        ruleSummary.textColor = .secondaryLabelColor
        ruleSummary.frame=NSRect(x:150,y:305,width:254,height:20)
        area.addSubview(ruleButton)
        area.addSubview(ruleSummary)
        updateSummary()
        area.frame.size.height += 103
        let zoneLabel = NSTextField(labelWithString: "会议时区")
        zoneLabel.font = .boldSystemFont(ofSize: 13)
        zoneLabel.frame = NSRect(x: 0, y: 407, width: 102, height: 21)
        zonePicker.frame = NSRect(x: 105, y: 403, width: 306, height: 30)
        zonePicker.setAccessibilityLabel("会议时区")
        zonePicker.toolTip = "用于 Rebuttal 和 Notification 时间。未注明时区的日程保留原日期。"
        let menu = NSMenu()
        for (index, choice) in ConferenceClock.choices.enumerated() {
            if index == ConferenceClock.common.count { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: choice.label, action: nil, keyEquivalent: "")
            item.representedObject = choice.id
        }
        zonePicker.menu = menu
        zonePicker.selectItem(at: zonePicker.indexOfItem(withRepresentedObject: initialZone))
        zonePicker.target = self
        zonePicker.action = #selector(mark)
        area.addSubview(zoneLabel)
        area.addSubview(zonePicker)
        area.frame.size.height += 37
        // Keep general settings above the credential editor in both layouts.
        for sub in area.subviews { sub.frame.origin.y -= 294 }
        area.frame=NSRect(x:20,y:465,width:408,height:213)
        alerts.frame=NSRect(x:0,y:179,width:405,height:26)
        alerts.state=initialAlerts ? .on : .off
        alerts.toolTip="刷新后提醒审稿状态和评分变化。首次导入、重复刷新和未返回的记录不会触发通知。"
        alerts.target=self
        alerts.action=#selector(mark)
        area.addSubview(alerts)
        hourly.state=initialHourly ? .on : .off
        install.state=initialInstall ? .on : .off
        hourly.toolTip="PaperDeck 运行期间按小时刷新。睡眠或锁屏后，在可用时补一次。"
        install.toolTip="启动及每 12 小时检查一次，自动安装前会等待你保存或放弃编辑。"
        for (i,option) in [hourly,install].enumerated() {
            option.frame=NSRect(x:i==0 ? 0:213,y:150,width:195,height:26)
            option.target=self
            option.action=#selector(mark)
            area.addSubview(option)
        }
        if first {
            area.addSubview(SetupGuide(y:area.frame.height+2))
            area.frame.size.height += 64
        }
        panel.title="PaperDeck · 首选项"
        panel.appearance=NSAppearance(named:.darkAqua)
        save.contentTintColor=NSColor(srgbRed:1,green:0.65,blue:0.78,alpha:1)
        remember.contentTintColor=save.contentTintColor
        panel.isReleasedWhenClosed=false
        panel.hidesOnDeactivate=false
        panel.save={ [weak self] in self?.saveChanges() }
        panel.delegate=self
        fullHeight=area.frame.maxY+12
        panel.setContentSize(NSSize(width:448,height:fullHeight))
        let root=panel.contentView!
        root.addSubview(area)
        root.addSubview(accountArea)
        if protectedFile {
            manage.frame=NSRect(x:15,y:95,width:418,height:32)
            manage.target=self;manage.action=#selector(editAccounts)
            accountNote.frame=NSRect(x:22,y:70,width:410,height:19)
            accountNote.font = .systemFont(ofSize:12)
            accountNote.textColor = .secondaryLabelColor
            root.addSubview(manage);root.addSubview(accountNote)
            resizeEditor(collapsed:true)
        } else {configureRows(.init())}
        for y:CGFloat in [70,187,296] {
            let line=NSBox(frame:NSRect(x:0,y:y,width:408,height:1))
            line.boxType = .separator
            accountArea.addSubview(line)
        }
        save.target=self;save.action=#selector(saveChanges)
        save.frame=NSRect(x:344,y:16,width:90,height:32)
        save.keyEquivalent="\r"
        cancel.title=first ? "稍后设置" : "取消"
        cancel.target=self;cancel.action=#selector(cancelChanges)
        cancel.frame=NSRect(x:249,y:16,width:94,height:32)
        cancel.keyEquivalent="\u{1b}"
        hint.frame=NSRect(x:20,y:20,width:229,height:22)
        hint.font = .systemFont(ofSize:12)
        for view:NSView in [hint,cancel,save] { root.addSubview(view) }
        panel.initialFirstResponder=author
        mark()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    private func updateSummary(){
        let edits=Correspondence.edits
        let n=papers().filter{$0.active && (edits[$0.id] ?? $0.detected)}.count
        ruleSummary.stringValue="已选 \(n) 篇"
    }
    @objc private func editCorrespondence(){
        guard !saving, panel.attachedSheet == nil else {return}
        panel.makeFirstResponder(nil)
        rows.forEach{$0.password.conceal()}
        CorrespondenceSheet(papers()).present(on:panel){ [weak self] in
            guard let self else { return }
            self.updateSummary()
            self.hint.stringValue=self.dirty ? "标记已保存 · 其他修改待保存" : "标记已保存 · 统计已更新"
            self.hint.textColor = self.dirty ? .systemOrange : .systemGreen
        }
    }

    private func finish() {
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        for row in rows { row.user.stringValue="";row.password.clear() }
        rows.removeAll()
        vault=nil
        panel.delegate=nil
        panel.save=nil
        panel.close()
        UserDefaults.standard.set(true,forKey:"accountSetup12")
        if Self.current === self { Self.current=nil }
    }
    func controlTextDidChange(_ obj:Notification) { mark() }
    @objc private func changePassword() {
        if masked {authorize { [weak self] in self?.changePassword() };return}
        guard let old=vault, !locked, !saving, !finished, remember.state == .on,
              panel.attachedSheet == nil else { return }
        panel.makeFirstResponder(nil)
        rows.forEach { $0.password.conceal() }
        guard let password=Self.prompt(.change) else { return }

        // A password change only re-encrypts the saved accounts. Never commit
        // pending edits, deletions or refresh choices from the preference form.
        let stored=AccountVault.Accounts(review:rows[0].original,ieee:rows[1].original,springer:rows[2].original)
        setBusy(true)
        hint.textColor = .secondaryLabelColor
        hint.stringValue="正在修改 App 密码…"
        Task { @MainActor in
            do {
                let enabled=rows.map { $0.login.enabled }
                let requested=initialDevice
                let (next,ok)=try await Task.detached(priority:.userInitiated) {
                    let next=try AccountVault.create(password,at:old.file,replacing:old).saving(stored)
                    return (next,Self.updateDevice(stored,enabled:enabled,vault:next,requested:requested))
                }.value
                vault=next
                setBusy(false)
                if !ok {
                    hint.textColor = .systemOrange
                    hint.stringValue="已改密 · 请重新保存自动登录"
                    return
                }
                hint.textColor = dirty ? .systemOrange : .systemGreen
                hint.stringValue = dirty ? "App 密码已修改 · 其他修改未保存" : "App 密码已修改"
            } catch {
                setBusy(false)
                hint.textColor = .systemRed
                hint.stringValue="App 密码未修改"
                NSAlert(error:error).runModal()
            }
        }
    }
    @objc private func mark() {
        guard !saving else { return }
        rows.forEach { $0.update() }
        remember.isEnabled = !masked
        device.isEnabled = !masked && remember.state == .on
        if remember.state == .off { device.state = .off }
        if remember.state == .off {
            for row in rows {
                row.password.conceal()
                row.user.isEnabled=false
                row.password.active.isEnabled=false
                row.password.eye.isEnabled=false
            }
        }
        changeButton.isHidden = (!masked && vault == nil) || remember.state == .off
        storageHint.stringValue=masked ? (rows.contains(where: {!$0.known && $0.login.enabled}) ?
            "旧账号名尚未同步。点眼睛验证一次，今后将直接显示账号。" :
            "点星号修改密码，点眼睛查看密码。验证后可管理密码保存方式。") : remember.state == .on ?
            (useDevice ? "保存时将自动登录密钥存入本机钥匙串，仅用于勾选「启动刷新」的账号。" : "用 App 密码保护，关闭首选项时重新锁定。") :
            "不保存账号或密码。可直接使用官网会话。"
        hint.textColor=dirty ? .systemOrange : .secondaryLabelColor
        hint.stringValue=dirty ? "有未保存的修改 · ⌘S 保存" : rows.contains { $0.login.limited } ? "限流期间只保存，稍后点刷新" : "普通设置无需解锁账号"
    }

    @objc private func toggleDeletion(_ sender:NSButton) {
        guard !saving, let row=rows.first(where: { $0.remove === sender }) else { return }
        if masked {
            authorize { [weak self] in self?.toggleDeletion(sender) }
            return
        }
        panel.makeFirstResponder(nil)
        row.password.conceal()
        row.deleting.toggle()
        mark()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { cancelChanges(); return false }
    @objc private func cancelChanges() {
        guard !saving else { return }
        panel.makeFirstResponder(nil)
        if dirty {
            let ask=NSAlert()
            ask.messageText="要保存对首选项的修改吗？"
            for label in ["保存","继续编辑","放弃修改"] { ask.addButton(withTitle:label) }
            switch ask.runModal() {
            case .alertFirstButtonReturn: saveChanges(); return
            case .alertThirdButtonReturn: break
            default: return
            }
        }
        finish()
    }

    private func setBusy(_ value:Bool) {
        saving=value
        review.login.savingPreferences=value
        ieee.login.savingPreferences=value
        springer.login.savingPreferences=value
        func setEnabled(_ view:NSView) {
            for sub in view.subviews {
                if let control=sub as? NSControl {
                    if let label=control as? NSTextField, !label.isEditable { continue }
                    control.isEnabled = !value
                } else { setEnabled(sub) }
            }
        }
        if let content=panel.contentView { setEnabled(content) }
        panel.standardWindowButton(.closeButton)?.isEnabled = !value
        save.title=value ? "保存中…" : "保存"
        if !value { mark() }
    }

    @objc private func saveChanges() {
        guard panel.attachedSheet == nil,!saving,!finished else { return }
        panel.makeFirstResponder(nil)
        do {
            if masked && rows.contains(where: { $0.usernameChanged }) {
                hint.textColor = .systemOrange
                hint.stringValue="账号已更改，请点密码框填写密码"
                return
            }
            guard locked || masked || (!review.refreshing && !ieee.refreshing && !springer.refreshing) else {
                hint.stringValue="同步中，稍后可保存。内容已保留。"
                return
            }
            author.stringValue=author.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            if !author.stringValue.isEmpty && AuthorRole.aliases(author.stringValue).isEmpty {
                hint.stringValue="请填写有效的作者姓名"
                panel.makeFirstResponder(author)
                return
            }
            if locked || masked || (automationChanged || initialName != author.stringValue || selectedZone != initialZone) && !rows.contains(where: { $0.changed }) &&
                (remember.state == .on) == initiallyRemembered && !deviceChanged {
                setBusy(true)
                saved(rows.map { $0.original },automatic:rows.map { $0.selected },profileOnly:true)
                return
            }
            let edits=try rows.map { try $0.draft() }
            let accounts=AccountVault.Accounts(review:edits[0],ieee:edits[1],springer:edits[2])
            let automatic=rows.map { $0.selected }
            let removed=rows.filter { $0.deleting }.map { $0.login.portal.rawValue }
            let old=vault
            let keep=remember.state == .on && !accounts.empty
            let requested=useDevice && keep && zip(edits,automatic).contains(where:{$0 != nil && $1})
            if !removed.isEmpty || (!accounts.empty && !keep) || (old != nil && !keep) {
                let ask=NSAlert()
                ask.messageText=removed.isEmpty ? (old != nil ? "移除本机保存的账号？":"放弃保存填写的账号和密码？") : "删除 "+removed.joined(separator:" 和 ")+" 的登录信息？"
                ask.informativeText=old != nil && !keep ? "保存后将移除本机加密文件，保留投稿记录。" : "将退出对应的 App 会话，保留投稿记录。"
                ask.addButton(withTitle:"取消")
                ask.addButton(withTitle:"确认")
                guard ask.runModal() == .alertSecondButtonReturn else { return }
            }
            let setup=keep && old == nil
            let password=setup ? Self.prompt(.setup) : nil
            guard !setup || password != nil else { return }
            guard !review.refreshing && !ieee.refreshing && !springer.refreshing else {
                hint.stringValue="同步中，稍后可保存。内容已保留。"
                hint.toolTip=hint.stringValue
                return
            }
            setBusy(true)
            hint.textColor = .secondaryLabelColor
            hint.stringValue=keep ? "正在加密保存…" : "正在应用设置…"
            let needsWrite=setup || zip(rows,edits).contains { $0.original != $1 }
            let file=AccountVault.location
            Task { @MainActor in
                do {
                    let (result,deviceOK) = try await Task.detached(priority:.userInitiated) { () throws -> (AccountVault?,Bool) in
                        if !keep {
                            try old?.remove()
                            return (nil,Self.updateDevice(.init(),enabled:automatic,vault:nil,requested:false))
                        }
                        let vault:AccountVault
                        if let password { vault=try AccountVault.create(password,at:file,replacing:old) }
                        else if let old { vault=old }
                        else { throw SubmissionReadError("尚未设置 App 密码") }
                        let next=needsWrite ? try vault.saving(accounts) : vault
                        return (next,Self.updateDevice(accounts,enabled:automatic,vault:next,requested:requested))
                    }.value
                    self.vault=result
                    self.saved(edits,automatic:automatic,deviceOK:deviceOK)
                } catch {
                    self.setBusy(false)
                    self.hint.textColor = .systemRed
                    self.hint.stringValue="保存失败，填写内容已保留"
                    NSAlert(error:error).runModal()
                }
            }
        } catch { NSAlert(error:error).runModal() }
    }
    private func saved(_ edits:[AccountSecret?],automatic:[Bool],profileOnly:Bool=false,deviceOK:Bool=true) {
        if (alerts.state == .on) != initialAlerts {
            UserDefaults.standard.set(alerts.state == .on,forKey:SubmissionAlerts.key)
            if alerts.state == .on { SubmissionAlerts.shared.requestAccess(onSave:true) }
        }
        if (hourly.state == .on) != initialHourly {
            UserDefaults.standard.set(hourly.state == .on,forKey:SubmissionClock.preference)
        }
        if (install.state == .on) != initialInstall {
            UserDefaults.standard.set(install.state == .on,forKey:"installUpdates")
            NotificationCenter.default.post(name:Notification.Name("PaperDeck.installChoice"),object:nil)
        }
        let changedZone = initialZone != selectedZone
        if changedZone { UserDefaults.standard.set(selectedZone, forKey: ConferenceClock.key) }
        let changedAuthor = AuthorRole.aliases(initialName) != AuthorRole.aliases(author.stringValue)
        if changedAuthor { UserDefaults.standard.set(true,forKey:"authorIdentityChanged") }
        UserDefaults.standard.set(author.stringValue,forKey:"authorNames")
        if changedAuthor {
            review.reassignAuthors()
            ieee.reassignAuthors()
            springer.reassignAuthors()
            NotificationCenter.default.post(name:Notification.Name("PaperDeck.trackedNameChanged"),object:nil)
        }
        if !profileOnly {
            UserDefaults.standard.set(remember.state != .on, forKey:"sessionOnlyLogin")
            if deviceOK && (!useDevice || edits.contains(where:{$0 != nil})) {
                UserDefaults.standard.set(useDevice,forKey:Self.deviceChoice)
            }
        }
        UserDefaults.standard.set(true,forKey:"shownSetup")
        review.login.savingPreferences=false
        ieee.login.savingPreferences=false
        springer.login.savingPreferences=false
        var starting=false
        for (i,row) in rows.enumerated() where !profileOnly {
            let login=row.login
            let record=edits[i]
            let enabled=automatic[i] && record != nil
            let changed=row.original != record
            let enrollment=deviceOK && useDevice && !initialDevice && enabled
            let toggled=record != nil && enabled != login.enabled
            guard changed || toggled || enrollment else { continue }
            if !enabled {login.disable()}
            else if changed || toggled {login.enable()}
            let start=enabled && deviceOK && !login.paused && !login.limited
            starting=starting || start
            if changed && row.original != nil && row.original?.account != record?.account {
                if login.portal == .springer { springer.resetLogin(refreshAfter:start) }
                else if login.portal == .ieee { ieee.resetLogin(refreshAfter:start) }
                else { review.resetLogin(refreshAfter:start) }
            } else if start {
                login.hide()
                if login.portal == .springer { springer.refresh() }
                else if login.portal == .ieee { ieee.refresh() } else { review.refresh() }
            }
        }
        finished=true
        hint.textColor = .systemGreen
        let result = edits.allSatisfy { $0 == nil } ? "设置已保存" : vault != nil ? "已加密保存" : "未保存账号"
        hint.stringValue=profileOnly ? (changedZone ? "已保存 · 会议时区已更新" : changedAuthor ? "已保存 · 作者统计已更新":"设置已保存") : result + (starting ? " · 正在刷新" : "")
        if !deviceOK {
            hint.textColor = .systemOrange
            hint.stringValue="已保存 · 自动登录设置失败"
            let alert=NSAlert()
            alert.messageText="已保存账号设置，钥匙串操作未完成"
            alert.informativeText="请解锁 Mac 后，在首选项重新保存。仍可在官网手动登录。"
            alert.runModal()
        }
        save.title="已保存"
        DispatchQueue.main.asyncAfter(deadline:.now()+0.9) { [weak self] in self?.finish() }
    }
}

// First-launch guidance lives in the preferences panel itself. The fields are
// usable immediately, including when Reduce Motion is enabled.
@MainActor
private final class SetupGuide: NSView {
    init(y:CGFloat) {
        super.init(frame:NSRect(x:0,y:y,width:408,height:60))
        let steps=[("person.crop.circle","1  填写姓名"),("key.fill","2  连接账号"),("arrow.triangle.2.circlepath","3  保存设置")]
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (i,step) in steps.enumerated() {
            let x=CGFloat(i)*139
            let card=NSView(frame:NSRect(x:x,y:5,width:130,height:48))
            card.wantsLayer=true
            card.layer?.cornerRadius=10
            card.layer?.backgroundColor=NSColor.systemPink.withAlphaComponent(0.12).cgColor
            let icon=NSImageView(frame:NSRect(x:8,y:14,width:20,height:20))
            icon.image=NSImage(systemSymbolName:step.0,accessibilityDescription:nil)
            icon.contentTintColor = .systemPink
            let text=NSTextField(labelWithString:step.1)
            text.font = .systemFont(ofSize:12,weight:.medium)
            text.frame=NSRect(x:32,y:14,width:98,height:19)
            card.addSubview(icon)
            card.addSubview(text)
            addSubview(card)
            if motion {
                let fade=CABasicAnimation(keyPath:"opacity")
                fade.fromValue=0.18
                fade.toValue=1.0
                fade.duration=0.48
                fade.beginTime=CACurrentMediaTime()+0.2+0.48*Double(i)
                fade.fillMode = .backwards
                fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
                card.layer?.add(fade, forKey:"guide")
            }
        }
    }
    required init?(coder:NSCoder) { fatalError() }
}
