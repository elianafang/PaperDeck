import AppKit

// Use an isolated pasteboard for the field-editor test. No global clipboard
// contents, external UI, network, login or Keychain access are needed.
@main struct VerifyEditing {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Editing.install()
        precondition(app.mainMenu?.items.last?.submenu?.items.contains(where: {
            $0.keyEquivalent == "v" && $0.action == #selector(NSText.paste(_:))
        }) == true)
        let pb=NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let sample="Fixture-7!中文"
        pb.setString(sample,forType:.string)
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:408,height:96),styleMask:[.titled],backing:.buffered,defer:false)
        for field:NSTextField in [EntryField(),SecretField()] {
            field.frame=NSRect(x:0,y:10,width:408,height:25)
            let area=NSView(frame:win.contentView!.bounds)
            win.contentView=area
            area.addSubview(field)
            Editing.installPasteMenu(field)
            precondition(field.menu?.items.first?.action == #selector(NSTextField.pasteEntry(_:)))
            precondition(field.menu?.items.first?.target === field)
            precondition(area.subviews.count==1 && field.frame.width==408)
            precondition(win.makeFirstResponder(field))
            guard let editor=field.currentEditor() as? NSTextView else { fatalError("no editor") }
            precondition(editor.readSelection(from:pb, type:.string))
            precondition(field.stringValue == sample)
            win.makeFirstResponder(nil)
            field.stringValue=""
        }
        let entry=PasswordEntry(name:"Fixture",frame:NSRect(x:0,y:40,width:408,height:26),area:win.contentView!)
        precondition([entry.plain,entry.secure,entry.mask].allSatisfy { $0.menu?.items.first?.target === entry })
        precondition(!win.contentView!.subviews.contains { ($0 as? NSButton)?.title=="粘贴" })
        var requestedPaste=false
        entry.protect(true) { action in
            if case .paste=action { requestedPaste=true }
        }
        let paste=entry.mask.menu!.items[0]
        precondition(app.sendAction(paste.action!,to:paste.target,from:paste))
        precondition(requestedPaste && entry.plain.stringValue.isEmpty && entry.secure.stringValue.isEmpty)
        entry.unlock(sample)
        precondition(entry.active === entry.secure)
        entry.toggle()
        precondition(entry.active === entry.plain && entry.stringValue==sample && entry.secure.stringValue=="")
        entry.conceal()
        precondition(entry.active === entry.secure && entry.stringValue==sample && entry.plain.stringValue=="")
        entry.clear()
        precondition(entry.stringValue=="")
        entry.stringValue = sample
        entry.setVisible(true)
        precondition(entry.plain.isEditable && entry.plain.stringValue == sample)
        precondition(win.makeFirstResponder(entry.plain))
        entry.plain.currentEditor()?.selectAll(nil)
        entry.plain.currentEditor()?.insertText("replacement")
        NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:win)
        precondition(entry.plain.isHidden && entry.plain.stringValue.isEmpty && entry.stringValue == "replacement")
        entry.toggle()
        precondition(entry.plain.isEditable && entry.stringValue == "replacement")
        entry.clear()
        precondition(entry.plain.stringValue.isEmpty && entry.secure.stringValue.isEmpty)
        print("Edits to saved fields survive hiding and loss of focus.")
        print("Password reveal, conceal and cleanup passed.")
        print("Plain and secure field editors, context menus and editing shortcuts passed.")
    }
}
