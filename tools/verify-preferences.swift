import AppKit
// Deliberately no WebKit connections or calls to real submission providers.
@MainActor class PaperStore {
    let login:PortalLogin
    var refreshing=false
    var requests=0, reassignments=0
    func reassignAuthors(){ reassignments+=1 }
    init(_ portal:Portal,defaults:UserDefaults){login=PortalLogin(portal,defaults:defaults)}
    func resetLogin(refreshAfter:Bool) { if refreshAfter {refresh()} }
    func refresh(){ requests+=1 }
}
@MainActor final class IEEEStore: PaperStore {
    static let dashboard=URL(string:"https://example.invalid/")!
}
@main struct Test {
    @MainActor static func main() {
        guard CommandLine.arguments.count > 1,
              AccountVault.location.path == URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture.data").path else {
            fatalError("Use test-preferences.sh with the isolated fixture location")
        }
        let cvpr = "thecvf.com/CVPR/2027/Conference/Authors"
        let acl = "aclweb.org/ACL/ARR/2026/October/Authors"
        let kdd = "KDD.org/2027/Research_Track_Cycle_1/Authors"
        let aoe = ConferenceClock().forConsole(cvpr)!
        let bj = ConferenceClock("Asia/Shanghai").forConsole(cvpr)!
        precondition(aoe.notification=="2027/02/25" && aoe.rebuttal=="2027/01/25 → 02/01 08:00")
        precondition(aoe.note.contains("02/01 23:59"))
        precondition(bj.notification=="2027/02/25 20:00 – 02/26 19:59" && bj.rebuttal=="2027/01/25–26 → 02/02 04:00")
        precondition(bj.note.contains("02/02 19:59"))
        precondition(ConferenceClock().forConsole(kdd)!.notification=="2026/11/14")
        precondition(ConferenceClock().forConsole("ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors")!.notification=="2027/01/04")
        precondition(ConferenceClock("system", system:TimeZone(identifier:"Asia/Shanghai")!).forConsole(cvpr)!.rebuttal == bj.rebuttal)
        precondition(ConferenceClock("UTC").forConsole(cvpr)!.rebuttal.contains("02/01 20:00"))
        precondition(ConferenceClock("America/New_York").forConsole(kdd)!.rebuttal.contains("10/14 07:59"))
        precondition(ConferenceClock("America/New_York").forConsole(cvpr)!.rebuttal.contains("02/01 15:00"))
        precondition(ConferenceClock("UTC").forConsole(acl)!.rebuttal == ConferenceClock().forConsole(acl)!.rebuttal)
        precondition(ConferenceClock("invalid").forConsole(cvpr)!.notification == aoe.notification)
        precondition(ConferenceClock.choices.allSatisfy { ["system","AoE"].contains($0.id) || TimeZone(identifier:$0.id) != nil })
        print("PASS conference dates, UTC, AoE, system, date rollover, daylight saving and unknown zones")
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Editing.install()
        let defaults=UserDefaults.standard
        let restart=CommandLine.arguments.contains("--restart")
        let suite="PaperDeck.Offline.UI."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        let a=PaperStore(.openReview,defaults:prefs)
        let b=IEEEStore(.ieee,defaults:prefs)
        let testKey="mock-local-123"
        let first=AccountSecret(account:"fixture one",password:"A-Example-1")
        let second=AccountSecret(account:"fixture two",password:"B-Example-2")
        let updated=AccountSecret(account:first.account,password:"A-Example-3")
        var phase=0, prompts=0, ticks=0, done=false
        let finish={ (status:Int32, reason:String) in
            print(reason)
            defaults.removePersistentDomain(forName:suite); defaults.removePersistentDomain(forName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)
            exit(status)
        }
        func descendants(_ view:NSView)->[NSView] { [view]+view.subviews.flatMap{descendants($0)} }
        func drive(){
            if done {return}
            if let sheet=NSApp.windows.first(where:{$0.title=="自定义通讯规则" && $0.isVisible}) {
                guard [10,12,14].contains(phase),sheet.sheetParent != nil else{return}
                let boxes=descendants(sheet.contentView!).compactMap{$0 as? NSButton}
                func box(_ title:String)->NSButton {boxes.first{$0.title==title}!}
                guard !boxes.contains(where:{$0.title=="Old Paper"}),
                      (box("Sample Paper").state == .on) == (phase==14),
                      (box("Auto Paper").state == .on) == (phase != 14)
                      else{finish(2,"Wrong selection");return}
                if phase != 14 { box("Sample Paper").performClick(nil);box("Auto Paper").performClick(nil) }
                let save=phase==12
                phase+=1;box(save ? "保存标记":"取消").performClick(nil);return
            }
            if let modal=NSApp.modalWindow {
                let children=descendants(modal.contentView!)
                let keys=children.compactMap{$0 as? SecretField}
                if keys.count != (phase==2 ? 2:1) || ![2,41,42,43,21].contains(phase) {finish(2,"Unexpected prompt");return}
                if phase==41 {
                    phase=42
                    NSApp.stopModal(withCode:.alertSecondButtonReturn)
                    return
                }
                prompts+=1
                for key in keys {key.stringValue=testKey}
                NSApp.stopModal(withCode:.alertFirstButtonReturn)
                return
            }
            if phase==0 && restart {
                guard b.requests==1 && a.requests==1 else {return}
                guard a.login.sessionAccount==nil,b.login.sessionAccount==nil,prompts==0 else{finish(2,"startup unlocked encrypted credentials");return}
                phase=1;Preferences.show(a,b,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==3 && !Preferences.inUse {
                phase=4;Preferences.show(a,b,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==6 && !Preferences.inUse {
                guard a.requests==2 && b.requests==1 && a.login.sessionAccount==nil && b.login.sessionAccount==nil && prompts==2 && ticks>0 else {
                    finish(2,"Failed login counts or UI heartbeat");return
                }
                done=true;finish(0,"PASS locked editor, cancellation, no credential handoff, two accounts, asynchronous save, double-save guard, single-account edit and prompt count");return
            }
            if phase==7 && !Preferences.inUse {
                phase=8;Preferences.show(a,b,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==17 && !Preferences.inUse {
                phase=18
                Preferences.show(a,b)
                return
            }
            guard let panel=NSApp.windows.first(where:{$0.title=="PaperDeck · 首选项" && $0.isVisible}) else {return}
            let children=descendants(panel.contentView!)
            let buttons=children.compactMap{$0 as? NSButton}
            let fields=children.compactMap{$0 as? NSTextField}.filter{$0.isEditable && !$0.isHidden}
            func field(_ label:String)->NSTextField?{fields.first{$0.accessibilityLabel()==label}}
            let locked=buttons.first{$0.title=="查看或修改账号…" && !$0.isHidden}
            if let entry=locked {
                guard field("OpenReview 账号")==nil,field("IEEE 密码")==nil else{finish(2,"Rendered protected fields");return}
                if phase==4 || phase==42 || (restart && phase==1) {
                    guard entry.isEnabled else{return}
                    if phase==4 {phase=41} else if phase==42 {phase=43} else {phase=21}
                    entry.performClick(nil)
                    return
                }
                if phase==41 || phase==43 || phase==21 {return}
            } else if phase==43 {phase=4} else if phase==21 {phase=1}
            if locked==nil && buttons.filter({$0.title=="启动刷新"}).count != 2 {finish(2,"missing independent controls");return}
            guard let picker=children.compactMap({$0 as? NSPopUpButton}).first(where:{$0.accessibilityLabel()=="会议时区"}) else {finish(2,"missing timezone");return}
            let zone = picker.selectedItem?.representedObject as? String
            if phase==16 {
                if buttons.contains(where:{$0.title=="已保存"}) { phase=17 }
                return
            }
            if phase==18 {
                guard locked != nil,zone=="Asia/Shanghai",a.requests==1,b.requests==1,prompts==1,a.reassignments==1,b.reassignments==1 else {finish(2,"timezone did not persist independently");return}
                done=true;finish(0,"PASS no prompt on restart, no login credentials, normal settings, timezone-only save, re-open and no extra account requests");return
            }
            if phase==2 || phase==5 || phase==9 {
                if buttons.contains(where:{$0.title=="保存中…"}) {ticks+=1;return}
                if buttons.contains(where:{$0.title=="已保存"}) {phase = phase == 9 ? 7 : phase+1}
                return
            }
            guard let save=buttons.first(where:{$0.title=="保存"}) else{return}
            guard let rule=buttons.first(where:{$0.title=="自定义通讯规则"}), let author=field("跟踪的作者姓名"),author.placeholderString=="请填写你的名字"
              else {finish(2,"Missing author field");return}
            if phase==8 {
                guard locked != nil,Correspondence.edits==["test":true,"auto":false], author.stringValue=="Alice Wu, 吴例",a.requests==1,b.requests==1,prompts==1,
                      a.reassignments==1,b.reassignments==1,AuthorRole.matches("Alice Wu"),!AuthorRole.matches("Example Name")
                      else {finish(2,"Name change affected accounts or did not persist");return}
                guard zone=="AoE" else {finish(2,"unexpected initial zone");return}
                picker.selectItem(at:picker.indexOfItem(withRepresentedObject:"Asia/Shanghai"))
                _ = picker.sendAction(picker.action,to:picker.target)
                phase=16;save.performClick(nil);return
            }
            guard let u=field("OpenReview 账号"),let p=field("OpenReview 密码"),
                  let x=field("IEEE 账号"),let y=field("IEEE 密码") else{return}
            if restart && phase==1 {
                guard u.stringValue==updated.account && p.stringValue==updated.password && x.stringValue==second.account && y.stringValue==second.password && prompts==1 else {finish(2,"unlock mismatch");return}
                phase=10;rule.performClick(nil);return
            }
            if phase==11 || phase==13 {phase+=1;rule.performClick(nil);return}
            if phase==15 {
                author.stringValue="  Alice Wu, 吴例  "
                phase=9;save.performClick(nil);return
            }
            if phase==0 {
                guard zone=="AoE" else {finish(2,"default isn't AoE");return}
                author.stringValue="Example Name"
                u.stringValue=first.account;p.stringValue=first.password
                x.stringValue=second.account;y.stringValue=second.password
                phase=2
                save.performClick(nil)
                save.performClick(nil)
            } else if phase==4 {
                guard author.stringValue=="Example Name",u.stringValue==first.account && p.stringValue==first.password && x.stringValue==second.account && y.stringValue==second.password else{finish(2,"lost edits");return}
                p.stringValue=updated.password
                phase=5
                save.performClick(nil)
            }
        }
        let timer=Timer(timeInterval:0.012,repeats:true) { _ in MainActor.assumeIsolated{drive()} }
        let modalTimer=Timer(timeInterval:0.04,repeats:true) { _ in MainActor.assumeIsolated{drive()} }
        RunLoop.main.add(timer,forMode:.default)
        RunLoop.main.add(modalTimer,forMode:.modalPanel)
        DispatchQueue.global().asyncAfter(deadline:.now()+14){print("UI timeout");exit(4)}
        DispatchQueue.main.async {
            if restart {a.login.enable();b.login.enable();Preferences.startup(a,b)}
            else {Preferences.show(a,b,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]})}
        }
        app.run()
    }
}
