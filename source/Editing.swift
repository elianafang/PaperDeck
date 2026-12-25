import AppKit

// Accessory apps have no Edit menu by default. Delegate all editing to the
// field editor, including its secure text rules and selection handling.
@MainActor
enum Editing {
    static func install() {
        let main = NSMenu()
        main.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = NSMenu(title:"PaperDeck")
        let edit = NSMenu(title:"编辑")
        for (title,action,key) in [("剪切",#selector(NSText.cut(_:)),"x"),
                                   ("复制",#selector(NSText.copy(_:)),"c"),
                                   ("粘贴",#selector(NSText.paste(_:)),"v"),
                                   ("全选",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:title,action:action,keyEquivalent:key)
        }
        main.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = main
    }
    static func handle(_ event:NSEvent, field:NSTextField) -> Bool {
        guard event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
              let editor=field.currentEditor(), field.window?.firstResponder === editor else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": editor.paste(nil)
        case "a": editor.selectAll(nil)
        default: return false
        }
        return true
    }
    static func addPaste(_ field:NSTextField, to area:NSView) {
        let button=NSButton(title:"粘贴",target:field,action:#selector(NSTextField.pasteEntry(_:)))
        button.frame=NSRect(x:345,y:field.frame.minY-1,width:66,height:28)
        button.bezelStyle = .rounded
        button.setAccessibilityLabel("粘贴"+(field.placeholderString ?? "内容"))
        field.frame.size.width=339
        area.addSubview(button)
        let menu=NSMenu()
        menu.addItem(withTitle:"粘贴",action:#selector(NSTextField.pasteEntry(_:)),keyEquivalent:"").target=field
        field.menu=menu
    }
}
extension NSTextField {
    @objc func pasteEntry(_ sender:Any?) {
        guard let window,window.makeFirstResponder(self) else { return }
        currentEditor()?.paste(sender)
    }
}
final class EntryField:NSTextField {
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        Editing.handle(event,field:self) || super.performKeyEquivalent(with:event)
    }
}
final class SecretField:NSSecureTextField {
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        Editing.handle(event,field:self) || super.performKeyEquivalent(with:event)
    }
}

// Both modes edit the same draft. A masked field never stands for an empty edit.
@MainActor
final class PasswordEntry: NSObject, NSTextFieldDelegate {
    let secure = SecretField()
    let plain = EntryField()
    let eye = NSButton()
    let mask = NSButton()
    enum Action {case reveal, edit, paste}
    private var request:((Action)->Void)?
    func protect(_ saved:Bool, request:@escaping (Action)->Void) {
        self.request=request
        secure.stringValue=""
        plain.stringValue=""
        secure.isHidden=true
        plain.isHidden=true
        mask.title=saved ? "********" : "输入密码"
        mask.isHidden=false
    }
    func unlock(_ value:String) {
        request=nil
        mask.isHidden=true
        secure.isHidden=false
        plain.isHidden=true
        secure.stringValue=value
        updateIcon()
    }
    @objc private func editProtected() {request?(.edit)}
    func perform(_ action:Action) {
        switch action {
        case .reveal: setVisible(true)
        case .edit: active.selectText(nil)
        case .paste: active.selectText(nil); active.pasteEntry(nil)
        }
    }
    var onEdit: (() -> Void)?
    var active: NSTextField { secure.isHidden ? plain : secure }
    var stringValue: String {
        get { active.stringValue }
        set { active.stringValue = newValue }
    }
    init(name:String, y:CGFloat, area:NSView) {
        super.init()
        for field:NSTextField in [secure,plain] {
            field.delegate = self
            field.placeholderString = name+" 密码"
            field.setAccessibilityLabel(name+" 密码")
            field.frame = NSRect(x:0,y:y,width:302,height:26)
            area.addSubview(field)
        }
        mask.frame=secure.frame
        mask.bezelStyle = .regularSquare
        mask.alignment = .left
        mask.font = .systemFont(ofSize:13)
        mask.toolTip="修改密码"
        mask.setAccessibilityLabel("修改"+name+"密码")
        mask.target=self
        mask.action=#selector(editProtected)
        mask.isHidden=true
        area.addSubview(mask)
        plain.isHidden = true
        plain.allowsEditingTextAttributes = false
        plain.isAutomaticTextCompletionEnabled = false
        eye.frame = NSRect(x:305,y:y-1,width:34,height:28)
        eye.isBordered=false
        eye.target=self
        eye.action=#selector(toggle)
        area.addSubview(eye)
        updateIcon()
        let paste=NSButton(title:"粘贴",target:self,action:#selector(pastePassword))
        paste.bezelStyle = .rounded
        paste.setAccessibilityLabel("粘贴"+name+" 密码")
        paste.frame=NSRect(x:345,y:y-1,width:66,height:28)
        area.addSubview(paste)
        for field:NSTextField in [secure,plain] {
            let menu=NSMenu()
            menu.addItem(withTitle:"粘贴",action:#selector(pastePassword),keyEquivalent:"").target=self
            field.menu=menu
        }
    }
    @objc private func pastePassword() {
        if let request {request(.paste);return}
        active.pasteEntry(nil)
    }
    private func updateIcon() {
        let title=secure.isHidden ? "隐藏密码" : "显示密码"
        eye.image=NSImage(systemSymbolName:secure.isHidden ? "eye.slash" : "eye",accessibilityDescription:title)
        eye.toolTip=title
        eye.setAccessibilityLabel(title)
    }
    func controlTextDidChange(_ obj: Notification) { onEdit?() }
    func controlTextDidBeginEditing(_ obj: Notification) {
        guard let editor = active.currentEditor() as? NSTextView else { return }
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.allowsUndo = false
    }

    @objc func toggle() {
        if let request {request(.reveal);return}
        setVisible(plain.isHidden)
    }
    @objc func conceal() { setVisible(false) }
    func setVisible(_ reveal: Bool) {
        guard request == nil, reveal == plain.isHidden else { return }
        let old = active
        let selection = old.currentEditor()?.selectedRange
        if selection != nil { old.window?.makeFirstResponder(nil) }
        let next: NSTextField = reveal ? plain : secure
        next.stringValue = old.stringValue
        old.stringValue = ""
        old.isHidden = true
        next.isHidden = false
        if let selection, next.window?.isKeyWindow == true {
            next.window?.makeFirstResponder(next)
            if NSMaxRange(selection) <= next.stringValue.utf16.count {
                next.currentEditor()?.selectedRange = selection
            }
        }
        updateIcon()
        NotificationCenter.default.removeObserver(self)
        if reveal {
            if let window = eye.window {
                NotificationCenter.default.addObserver(self, selector:#selector(conceal), name:NSWindow.didResignKeyNotification, object:window)
            }
            NotificationCenter.default.addObserver(self, selector:#selector(conceal), name:NSApplication.didResignActiveNotification, object:nil)
        }
    }
    func clear() {
        conceal()
        plain.stringValue = ""
        secure.stringValue = ""
        onEdit = nil
    }
}
