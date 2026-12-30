import AppKit
// Deliberately no WebKit connections or calls to real submission providers.
@MainActor class PaperStore {
    static func cmtStore()->PaperStore {PaperStore(.cmt,defaults:UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!)}
    let login:PortalLogin
    var refreshing=false
    var requests=0, reassignments=0
    func reassignAuthors(){ reassignments+=1 }
    init(_ portal:Portal,defaults:UserDefaults){login=PortalLogin(portal,defaults:defaults)}
    func resetLogin(refreshAfter:Bool) { if refreshAfter {refresh()} }
    func refresh(quiet:Bool=false){ requests+=1 }
}
@MainActor final class IEEEStore: PaperStore {
    var automaticRefresh=true
    static let dashboard=URL(string:"https://example.invalid/")!
}
@MainActor final class PublisherStores {
    let taylor=IEEEStore(.taylor,defaults:UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!)
    let wiley=IEEEStore(.wiley,defaults:UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!)
    let frontiers=IEEEStore(.frontiers,defaults:UserDefaults(suiteName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)!)
    var stores:[IEEEStore] { [taylor,wiley,frontiers] }
    var busy:Bool {false}
}
@MainActor final class AccountDeck {
    static var current:AccountDeck?=AccountDeck()
    let publishers=PublisherStores()
    let cmt=PaperStore.cmtStore()
}
@main struct Test {
    @MainActor static func main() {
        let start=Date(timeIntervalSince1970:10000)
        var clockTest=SubmissionClock(now:start)
        precondition(!clockTest.due(at:start.addingTimeInterval(3599)) && clockTest.due(at:start.addingTimeInterval(3600)))
        let wake=start.addingTimeInterval(13000)
        precondition(clockTest.due(at:wake))
        clockTest.started(at:wake)
        precondition(!clockTest.due(at:wake) && !clockTest.due(at:wake.addingTimeInterval(3599)))
        guard CommandLine.arguments.count > 1,
              AccountVault.location.path == URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture.data").path else {
            fatalError("Use test-preferences.sh with the isolated fixture location")
        }
        guard let log = try? ChangeLog.load() else { fatalError("Missing bundled release history") }
        let versions = log.entries.map(\.version)
        let baseline = (0...6).map { "1.0.\($0)" } + ["1.1.0", "1.1.1"] + (0...26).map { "1.2.\($0)" }
        precondition(Set(baseline).isSubset(of: Set(versions)) && Set(versions).count == versions.count)
        precondition(versions == versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending })
        precondition(log.matching("  ").count == versions.count && log.matching("v9.9.98765").isEmpty)
        precondition(log.matching(" V1.2.1 ").map(\.version) == ["1.2.1"])
        precondition(log.matching("1.2.9").map(\.version) == ["1.2.9"])
        precondition(log.matching("windows  小组件").contains { $0.version == "1.2.26" })
        precondition(log.matching("1.2.26 orcid").map(\.version) == ["1.2.26"])
        let merged = log.matching("1.2.26 CMT Windows ORCID IEEE 统计")
        precondition(merged.count == 1 && merged[0].notes.count == 6)
        precondition(!merged[0].title.contains("修订版") && merged[0].notes.last?.contains("统计") == true)
        precondition(log.matching("1.0.0 orcid").isEmpty)
        print("PASS offline release history, version ordering, exact versions and combined keyword search")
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
        let sn=IEEEStore(.springer,defaults:prefs)
        let testKey="mock-local-123"
        let first=AccountSecret(account:"fixture one",password:"A-Example-1")
        let tf=AccountSecret(account:"tf@example.invalid",password:"Demo-TF")
        let fr=AccountSecret(account:"fr@example.invalid",password:"Demo-Frontiers")
        let cm=AccountSecret(account:"cm@example.invalid",password:"Demo-CMT")
        let wi=AccountSecret(account:"wi@example.invalid",password:"Demo-WI")
        let third=AccountSecret(account:"springer@example.invalid",password:"Demo-Three")
        let second=AccountSecret(account:"fixture two",password:"B-Example-2")
        let updated=AccountSecret(account:first.account,password:"A-Example-3")
        let replacement="A9b!"
        if CommandLine.arguments.contains("--check-password-change") {
            defer { defaults.removePersistentDomain(forName:suite) }
            guard let (_,stored) = try? AccountVault.unlock(replacement,at:AccountVault.location),
                  stored.review == updated, stored.ieee == second,stored.springer == third, stored.taylor==tf, stored.wiley==wi,stored.cmt==cm,stored.frontiers==fr,
                  (try? AccountVault.unlock(testKey,at:AccountVault.location)) == nil
                  else { fatalError("App password change did not survive process restart") }
            print("PASS fresh process accepts only the new password and preserves seven accounts")
            return
        }
        weak var handledPrompt:NSWindow?
        var pressingSubmit=false
        var beforeChange:Data?
        var phase=0, prompts=0, ticks=0, done=false
        let finish={ (status:Int32, reason:String) in
            print(reason)
            defaults.removePersistentDomain(forName:suite); defaults.removePersistentDomain(forName:"PaperDeckFixtures."+AccountVault.location.deletingLastPathComponent().lastPathComponent)
            exit(status)
        }
        func descendants(_ view:NSView)->[NSView] { [view]+view.subviews.flatMap{descendants($0)} }
        func drive(){
            if done || pressingSubmit || phase==30 {return}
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
                if [50,52,53,54].contains(phase) {
                    guard keys.count==2,
                          let first=keys.first(where:{$0.placeholderString=="新 App 密码"}),
                          let confirm=keys.first(where:{$0.placeholderString=="再次输入新 App 密码"}),
                          let submit=children.compactMap({$0 as? NSButton}).first(where:{$0.title=="保存新密码"}),
                          first.isEnabled && confirm.isEnabled && !first.isHidden && !confirm.isHidden,
                          (try? Data(contentsOf:AccountVault.location))==beforeChange
                    else {finish(2,"Missing password fields or premature write");return}
                    if phase==50 {
                        first.stringValue="discard"
                        handledPrompt=modal
                        phase=51
                        NSApp.stopModal(withCode:.alertSecondButtonReturn)
                    } else {
                        first.stringValue=phase==52 ? "abc":replacement
                        confirm.stringValue=phase==53 ? "mismatch":first.stringValue
                        phase+=1
                        pressingSubmit=true
                        submit.performClick(nil)
                        pressingSubmit=false
                    }
                    return
                }
                if handledPrompt === modal {return}
                handledPrompt=modal
                if keys.count != (phase==2 ? 2:1) || ![2,41,42,43,21,57].contains(phase) {finish(2,"Unexpected prompt at phase \(phase), secure fields \(keys.count)");return}
                if phase==41 {
                    phase=42
                    NSApp.stopModal(withCode:.alertSecondButtonReturn)
                    return
                }
                prompts+=1
                for key in keys {key.stringValue=phase==57 ? replacement:testKey}
                NSApp.stopModal(withCode:.alertFirstButtonReturn)
                return
            }
            if phase==0 && restart {
                guard b.requests==1 && a.requests==1 else {return}
                guard a.login.sessionAccount==nil,b.login.sessionAccount==nil,prompts==0 else{finish(2,"startup unlocked encrypted credentials");return}
                phase=1;Preferences.show(a,b,sn,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==3 && !Preferences.inUse {
                phase=4;Preferences.show(a,b,sn,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==6 && !Preferences.inUse {
                guard sn.requests==1 && a.requests==2 && b.requests==1 && a.login.sessionAccount==nil && b.login.sessionAccount==nil && prompts==2 && ticks>0 else {
                    finish(2,"Failed login counts or UI heartbeat");return
                }
                done=true;finish(0,"PASS locked editor, cancellation, no credential handoff, seven accounts, asynchronous save, double-save guard, single-account edit and prompt count");return
            }
            if phase==7 && !Preferences.inUse {
                phase=8;Preferences.show(a,b,sn,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]});return
            }
            if phase==17 && !Preferences.inUse {
                phase=18
                Preferences.show(a,b,sn)
                return
            }
            guard let panel=NSApp.windows.first(where:{$0.title=="PaperDeck · 首选项" && $0.isVisible}) else {return}
            let children=descendants(panel.contentView!)
            let buttons=children.compactMap{$0 as? NSButton}
            let fields=children.compactMap{$0 as? NSTextField}.filter{$0.isEditable && !$0.isHidden}
            func field(_ label:String)->NSTextField?{fields.first{$0.accessibilityLabel()==label}}
            guard !buttons.contains(where:{$0.title=="粘贴"}),
                  let name=field("跟踪的作者姓名"), name.menu?.items.first?.title=="粘贴" else {
                finish(2,"Unexpected paste button or missing author context menu");return
            }
            let locked=buttons.first{$0.title=="查看或修改账号…" && !$0.isHidden}
            if let entry=locked {
                guard field("OpenReview 账号")==nil,field("IEEE 密码")==nil,field("Springer Nature 密码")==nil else{finish(2,"Rendered protected fields");return}
                if phase==56 || phase==4 || (restart && phase==1) {
                    guard entry.isEnabled else{return}
                    entry.performClick(nil);return
                }
            }
            if let mask=buttons.first(where:{$0.accessibilityLabel()=="修改OpenReview密码" && !$0.isHidden}) {
                guard buttons.filter({!$0.isHidden && $0.title=="********"}).count==Portal.managed.count,
                      field("OpenReview 账号")?.stringValue==first.account,
                      field("IEEE 账号")?.stringValue==second.account,
                      field("Springer Nature 账号")?.stringValue==third.account,
                      field("Taylor & Francis 账号")?.stringValue==tf.account,
                      field("Wiley 账号")?.stringValue==wi.account,
                      field("CMT 账号")?.stringValue==cm.account,
                      field("Frontiers 账号")?.stringValue==fr.account,
                      children.compactMap({$0 as? NSTextField}).filter({$0.accessibilityLabel()?.hasSuffix(" 密码")==true}).allSatisfy({$0.isHidden && $0.stringValue.isEmpty}),
                      let eye=buttons.first(where:{$0.toolTip=="显示密码"}) else {finish(2,"masked list leaked or hid an account");return}
                guard mask.isEnabled else{return}
                if phase==4 {
                    let badges=children.compactMap{$0 as? NSTextField}.filter{$0.stringValue=="已保存"}
                    guard badges.count==Portal.managed.count, badges.allSatisfy({ $0.textColor != .labelColor }),
                          mask.menu?.items.first?.title=="粘贴" else {finish(2,"Missing account badges or protected paste menu");return}
                    guard prompts==1,!Preferences.blocksUpdate else {finish(2,"opening account list prompted or blocked updates");return}
                    phase=41;eye.performClick(nil);return
                }
                if phase==42 {phase=43;mask.performClick(nil);return}
                if restart && phase==1 {
                    guard prompts==0,!Preferences.blocksUpdate else {finish(2,"restart list required unlock");return}
                    phase=21;eye.performClick(nil);return
                }
                if phase==56 {phase=57;mask.performClick(nil);return}
                return
            } else if phase==43 {phase=4} else if phase==21 {
                guard let open=field("OpenReview 密码"),!(open is SecretField), field("IEEE 密码") is SecretField else {finish(2,"eye reveal scope");return}
                print("PASS masked account list, reveal after verification only, other passwords remain hidden")
                phase=1
            }
            if locked==nil && buttons.filter({$0.title=="启动刷新"}).count != Portal.managed.count {finish(2,"missing independent controls");return}
            guard let picker=children.compactMap({$0 as? NSPopUpButton}).first(where:{$0.accessibilityLabel()=="会议时区"}) else {finish(2,"missing timezone");return}
            let zone = picker.selectedItem?.representedObject as? String
            if phase==16 {
                if buttons.contains(where:{$0.title=="已保存"}) { phase=17 }
                return
            }
            guard !buttons.contains(where: { ["桌面小组件","通知中心小组件","如何添加？"].contains($0.title) }),
                  !children.contains(where: { $0.accessibilityLabel()=="通知中心显示内容" })
                else {finish(2,"obsolete widget preferences");return}
            guard let alerts=buttons.first(where:{$0.title=="投稿状态变化时发送桌面通知"}),
                  let hourly=buttons.first(where:{$0.title=="每小时后台刷新投稿"}),
                  let install=buttons.first(where:{$0.title=="自动安装软件更新"}) else {finish(2,"missing automation controls");return}
            if phase==18 {
                guard alerts.state == .on, hourly.state == .off, install.state == .off, !Preferences.blocksUpdate else {finish(2,"settings blocked updater");return}
                guard locked != nil,zone=="Asia/Shanghai",a.requests==1,b.requests==1,prompts==1,a.reassignments==1,b.reassignments==1 else {finish(2,"timezone did not persist independently");return}
                guard children.compactMap({$0 as? NSSlider}).contains(where:{$0.accessibilityLabel()=="全局字号" && $0.integerValue==150}) else {finish(2,"font setting not saved");return}
                print("PASS global scale range and persistence")
                print("PASS no prompt on restart, notification toggle, timezone save and no extra account requests")
                phase=56;return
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
                guard alerts.state == .off, hourly.state == .on, install.state == .on, !Preferences.blocksUpdate else {finish(2,"automatic defaults");return}
                guard let scale=children.compactMap({$0 as? NSSlider}).first(where:{$0.accessibilityLabel()=="全局字号"}),scale.minValue==80,scale.maxValue==150 else {finish(2,"scale slider range");return}
                scale.integerValue=150
                _=scale.sendAction(scale.action,to:scale.target)
                alerts.performClick(nil)
                guard Preferences.blocksUpdate && !alerts.frame.intersects(hourly.frame) else {finish(2,"notification checkbox layout or state");return}
                hourly.performClick(nil);install.performClick(nil)
                guard Preferences.blocksUpdate else {finish(2,"unsaved preferences must block restart");return}
                picker.selectItem(at:picker.indexOfItem(withRepresentedObject:"Asia/Shanghai"))
                _ = picker.sendAction(picker.action,to:picker.target)
                phase=16;save.performClick(nil);return
            }
            guard let u=field("OpenReview 账号"),let p=field("OpenReview 密码"),
                  let x=field("IEEE 账号"),let y=field("IEEE 密码"),
                  let su=field("Springer Nature 账号"),let sp=field("Springer Nature 密码") else{return}
            if restart && phase==1 {
                guard su.stringValue==third.account,sp.stringValue==third.password,u.stringValue==updated.account && p.stringValue==updated.password && x.stringValue==second.account && y.stringValue==second.password && prompts==1 else {finish(2,"unlock mismatch prompts=\(prompts) fields=\([su.stringValue==third.account,sp.stringValue==third.password,u.stringValue==updated.account,p.stringValue==updated.password,x.stringValue==second.account,y.stringValue==second.password])");return}
                beforeChange=try? Data(contentsOf:AccountVault.location)
                guard beforeChange != nil else {finish(2,"Missing test vault");return}
                author.stringValue="Not saved"
                guard let change=buttons.first(where:{$0.title=="改 App 密码" && !$0.isHidden && $0.isEnabled}) else {finish(2,"Missing change button");return}
                phase=50;change.performClick(nil)
                if phase==50 {finish(2,"Clicking change password did not immediately show the password dialog")}
                return
            }
            if phase==51 {
                guard (try? Data(contentsOf:AccountVault.location))==beforeChange,author.stringValue=="Not saved",
                      let change=buttons.first(where:{$0.title=="改 App 密码"}) else{finish(2,"Cancel lost edits or changed vault");return}
                p.stringValue="unsaved login draft"
                phase=52;change.performClick(nil);return
            }
            if phase==55 {
                guard save.isEnabled else {ticks+=1;return}
                guard let (_,stored)=try? AccountVault.unlock(replacement,at:AccountVault.location),
                    (try? AccountVault.unlock(testKey,at:AccountVault.location))==nil,
                    stored.review==updated,stored.ieee==second,stored.springer==third,p.stringValue=="unsaved login draft",
                    author.stringValue=="Not saved",a.requests==1,b.requests==1,
                    children.compactMap({$0 as? NSTextField}).contains(where:{$0.stringValue.contains("App 密码已修改")})
                    else{finish(2,"Password change did not preserve the seven accounts and drafts");return}
                p.stringValue=updated.password
                author.stringValue="Example Name"
                print("PASS immediate password dialog, cancel, minimum length, mismatch, new key, old key rejected and drafts preserved")
                phase=10;rule.performClick(nil);return
            }
            if phase==57 {
                guard su.stringValue==third.account,sp.stringValue==third.password,prompts==2,u.stringValue==updated.account,p.stringValue==updated.password,
                      x.stringValue==second.account,y.stringValue==second.password else{finish(2,"New password did not reopen saved accounts");return}
                phase=30
                for (tag,site) in Portal.managed.map(\.rawValue).enumerated(){
                    guard let menu=children.compactMap({$0 as? NSPopUpButton}).first(where:{$0.accessibilityLabel()==site+" 切换或添加账号"}) else {finish(2,"missing profile menu");return}
                    func select(_ index:Int){
                        menu.selectItem(withTag:index)
                        _=menu.sendAction(menu.action,to:menu.target)
                    }
                    select(-1)
                    let fields=descendants(panel.contentView!).compactMap{$0 as? NSTextField}.filter{$0.accessibilityLabel()==site+" 账号"}
                    let point=NSPoint(x:menu.frame.midX,y:menu.frame.midY)
                    let area=menu.superview!
                    guard fields.count==2,fields[0].superview!.isHidden,fields[1].stringValue.isEmpty,
                        area.hitTest(area.convert(point,to:area.superview))===menu else {finish(2,"account selection obscured or reused primary");return}
                    fields[1].stringValue="draft"
                    select(tag)
                    guard !fields[0].superview!.isHidden && fields[1].superview!.isHidden else {finish(2,"primary hidden");return}
                    select(Portal.managed.count+tag)
                    guard !fields[1].superview!.isHidden && fields[1].stringValue=="draft" else {finish(2,"lost extra draft");return}
                }
                print("PASS profile switcher hit testing, isolated drafts, all seven platforms")
                done=true;finish(0,"PASS reopened seven saved accounts using the new App password");return
            }
            if phase==11 || phase==13 {phase+=1;rule.performClick(nil);return}
            if phase==15 {
                author.stringValue="  Alice Wu, 吴例  "
                phase=9;save.performClick(nil);return
            }
            if phase==0 {
                guard let history=buttons.first(where:{$0.title==ChangeLogWindow.menuTitle}),
                      let section=history.superview, section.bounds.contains(history.frame),
                      !section.subviews.contains(where:{$0 !== history && $0.frame.intersects(history.frame)}) else {
                    finish(2,"Missing or overlapping change log button");return
                }
                let oldName=name.stringValue, oldDirty=Preferences.blocksUpdate
                history.performClick(nil)
                let menu=ChangeLogWindow.shared.menuItem()
                guard let action=menu.action, NSApp.sendAction(action,to:menu.target,from:menu) else {
                    finish(2,"Change log action failed");return
                }
                let windows=NSApp.windows.filter{$0.title=="PaperDeck · 更新日志" && $0.isVisible}
                guard windows.count==1,let log=windows.first else { finish(2,"Duplicate or missing change log");return }
                log.close()
                guard Preferences.blocksUpdate==oldDirty, name.stringValue==oldName, panel.isVisible else {
                    finish(2,"Change log affected preferences");return
                }
                print("PASS shared change log window, layout and retained preferences")
                for (account,secret) in [(u,p),(x,y),(su,sp)] {
                    let userRect=account.convert(account.bounds,to:nil), passwordRect=secret.convert(secret.bounds,to:nil)
                    guard userRect.minY==passwordRect.minY, userRect.maxX<passwordRect.minX,
                          account.menu?.items.first?.title=="粘贴",secret.menu?.items.first?.title=="粘贴" else {
                        finish(2,"Unaligned credentials or missing context menu");return
                    }
                }
                guard let device=buttons.first(where:{$0.title=="钥匙串自动登录"}),
                      device.isEnabled,device.state == .on,!MacAutoLogin.configured
                else {finish(2,"Missing default or premature keychain use");return}
                phase=30
                device.performClick(nil)
                phase=0
                guard device.state == .off else {finish(2,"Cannot opt out");return}
                guard zone=="AoE" else {finish(2,"default isn't AoE");return}
                author.stringValue="Example Name"
                u.stringValue=first.account;p.stringValue=first.password
                x.stringValue=second.account;y.stringValue=second.password
                su.stringValue=third.account;sp.stringValue=third.password
                field("Taylor & Francis 账号")?.stringValue=tf.account
                field("Taylor & Francis 密码")?.stringValue=tf.password
                field("Wiley 账号")?.stringValue=wi.account
                field("Wiley 密码")?.stringValue=wi.password
                field("CMT 账号")?.stringValue=cm.account
                field("CMT 密码")?.stringValue=cm.password
                field("Frontiers 账号")?.stringValue=fr.account
                field("Frontiers 密码")?.stringValue=fr.password
                phase=2
                save.performClick(nil)
                save.performClick(nil)
            } else if phase==4 {
                guard buttons.first(where:{$0.title=="钥匙串自动登录"})?.state == .off, !MacAutoLogin.configured else {finish(2,"Automatic login opt-out lost");return}
                print("PASS automatic login preselected for new accounts, opt-out survives reopening")
                guard su.stringValue==third.account,sp.stringValue==third.password,author.stringValue=="Example Name",u.stringValue==first.account && p.stringValue==first.password && x.stringValue==second.account && y.stringValue==second.password else{finish(2,"lost edits");return}
                guard let remove=buttons.first(where:{$0.accessibilityLabel()=="删除 IEEE 登录信息"}),
                      remove.image != nil,remove.imagePosition == .imageOnly else{finish(2,"Missing delete icon");return}
                _=remove.sendAction(remove.action,to:remove.target)
                guard !x.isEnabled, !y.isEnabled,remove.accessibilityLabel()=="撤销删除 IEEE 登录信息" else{finish(2,"Missing undo");return}
                _=remove.sendAction(remove.action,to:remove.target)
                guard x.isEnabled,y.isEnabled,x.stringValue==second.account,y.stringValue==second.password else {finish(2,"Undo lost account");return}
                print("PASS two-column account layout, status badges, context menus and delete/undo")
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
            if restart {a.login.enable();b.login.enable();sn.login.enable();Preferences.startup(a,b,sn)}
            else {Preferences.show(a,b,sn,papers:{[.init(id:"test",title:"Sample Paper",detail:"Example #123",active:true,detected:false),.init(id:"auto",title:"Auto Paper",detail:"Example #4",active:true,detected:true),.init(id:"old",title:"Old Paper",detail:"Old #4",active:false,detected:false)]})}
        }
        app.run()
    }
}
