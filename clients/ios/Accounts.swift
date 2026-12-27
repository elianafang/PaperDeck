import WebKit
import SwiftUI
import Security
import LocalAuthentication
import CryptoKit

// The optional biometric item belongs only to the app, not the shared group.
enum Biometric {
    static let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "app.paperdeck.mobile")+".unlock",
        kSecAttrAccount as String:"device"]
    static func forget() throws {
        let code = SecItemDelete(query as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else {throw SubmissionReadError("无法移除生物识别授权")}
    }
    static func enroll(_ password:String) throws {
        guard let acl = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                        .biometryCurrentSet,nil) else {throw SubmissionReadError("无法使用生物识别")}
        try forget()
        var q=query
        q[kSecValueData as String]=Data(password.utf8)
        q[kSecAttrAccessControl as String]=acl
        guard SecItemAdd(q as CFDictionary,nil)==errSecSuccess else {throw SubmissionReadError("无法启用生物识别，请使用 App 密码")}
    }
    static func unlock() throws -> String {
        let context=LAContext()
        context.localizedReason="解锁 PaperDeck 投稿账号"
        var q=query
        q[kSecReturnData as String]=true
        q[kSecUseAuthenticationContext as String]=context
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess, let data=result as? Data,
              let text=String(data:data,encoding:.utf8) else {throw SubmissionReadError("未完成生物识别，可改用 App 密码")}
        return text
    }
}

// Device-local automatic login is independent of the account editor. This
// item cannot unlock the vault and is never shared with widgets or Safari.
enum DeviceLogin {
    static let option = "deviceAutomaticLogin"
    private struct Entry: Codable {
        let revision:Data
        let accounts:AccountVault.Accounts
    }
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "app.paperdeck.mobile")+".autologin.v1",
         kSecAttrAccount as String:"local",
         kSecAttrSynchronizable as String:false]
    }
    static func remove() throws {
        let result=SecItemDelete(query as CFDictionary)
        guard result==errSecSuccess || result==errSecItemNotFound else {
            throw SubmissionReadError("未能移除本机自动登录凭据，请解锁设备后重试")
        }
    }
    private static func revision() throws -> Data {
        Data(SHA256.hash(data:try Data(contentsOf:AccountVault.location)))
    }
    static func replace(_ accounts:AccountVault.Accounts) throws {
        if accounts.empty {try remove();return}
        let entry=Entry(revision:try revision(),accounts:accounts)
        let attrs:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(entry),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var result=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if result==errSecItemNotFound {
            result=SecItemAdd(query.merging(attrs){_,new in new} as CFDictionary,nil)
        }
        guard result==errSecSuccess else {throw SubmissionReadError("无法在本机启用自动登录，请解锁设备后重试")}
    }
    static func read() -> AccountVault.Accounts? {
        var q=query
        q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,
              let bytes=result as? Data,
              let entry=try? JSONDecoder().decode(Entry.self,from:bytes),
              let revision=try? revision(),entry.revision==revision else {return nil}
        return entry.accounts
    }
}
extension AccountVault.Profile {
    var key:String {portal.rawValue+"~"+id.uuidString.lowercased().replacingOccurrences(of:"-",with:"")}
    static func identifier(_ key:String)->UUID? {
        guard let raw=key.split(separator:"~").last,raw.count==32,key.contains("~") else {return nil}
        var str=String(raw)
        for at in [20,16,12,8] {str.insert("-",at:str.index(str.startIndex,offsetBy:at))}
        return UUID(uuidString:str)
    }
}
extension AccountVault.Accounts {
    func forRefresh(_ reviewOn:Bool,_ ieeeOn:Bool,_ trackersOn:Bool,_ springerOn:Bool=true,_ taylorOn:Bool=true,_ wileyOn:Bool=true)->Self {
        .init(review:reviewOn ? review:nil,ieee:ieeeOn ? ieee:nil,springer:springerOn ? springer:nil,taylor:taylorOn ? taylor:nil,wiley:wileyOn ? wiley:nil,extras:extras?.filter(\.profile.enabled),aliases:aliases,trackers:trackersOn ? trackers:nil)
    }
}

// Commit the platform choices with the account file, independently of optional
// Keychain enrollment. A failed enrollment must not revive the previous session.
struct RefreshSettings {
    var review=true, ieee=true, trackers=true, cookies=false
    var interval=30
    var springer=true,taylor=true,wiley=true
    func commit(_ previous:AccountVault.Accounts,_ next:AccountVault.Accounts,to defaults:UserDefaults) {
        for (name,old,new) in [("OpenReview",previous.review,next.review),("IEEE",previous.ieee,next.ieee),("Springer Nature",previous.springer,next.springer),("Taylor & Francis",previous.taylor,next.taylor),("Wiley",previous.wiley,next.wiley)] {
            if old?.account != new?.account {
                defaults.set(true,forKey:"reset."+name)
                defaults.removeObject(forKey:"connected."+name)
            }
            if old != new {
                RefreshSchedule(defaults:defaults).reset(name)
                defaults.removeObject(forKey:"paused."+name)
                defaults.removeObject(forKey:"denied."+name)
            }
        }
        if previous.trackers != next.trackers {RefreshSchedule(defaults:defaults).reset("Elsevier")}
        let oldKeys=defaults.stringArray(forKey:"additionalProfiles") ?? []
        let keys=(next.extras ?? []).map{$0.profile.key}
        for key in oldKeys where !keys.contains(key) {
            for prefix in ["paused.","auto.","denied.","connected.","alias."] {defaults.removeObject(forKey:prefix+key)}
            RefreshSchedule(defaults:defaults).reset(key)
            if let id=AccountVault.Profile.identifier(key) {Task { @MainActor in
                    let data=WKWebsiteDataStore(forIdentifier:id)
                    await data.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast)
                }}
        }
        defaults.set(keys,forKey:"additionalProfiles")
        for item in next.extras ?? [] {
            let key=item.profile.key
            defaults.set(item.profile.enabled,forKey:"auto."+key)
            defaults.set(item.profile.alias,forKey:"alias."+key)
            if !((previous.extras ?? []).contains(item)) {
                RefreshSchedule(defaults:defaults).reset(key)
                defaults.removeObject(forKey:"denied."+key)
                defaults.removeObject(forKey:"paused."+key)
            }
        }
        defaults.set(next.aliases ?? [:],forKey:"profileAliases")
        defaults.set(springer,forKey:"auto.Springer Nature")
        defaults.set(taylor,forKey:"auto.Taylor & Francis")
        defaults.set(wiley,forKey:"auto.Wiley")
        defaults.set(review,forKey:"auto.OpenReview")
        defaults.set(ieee,forKey:"auto.IEEE")
        defaults.set(trackers,forKey:"auto.Elsevier")
        defaults.set(cookies,forKey:CookieChoice.key)
        defaults.set(interval,forKey:"period")
    }
}

@MainActor
final class Credentials: ObservableObject {
    @Published private(set) var vault:AccountVault?
    @Published private(set) var list=AccountVault.Accounts()
    private var session=AccountVault.Accounts()
    private let defaults=UserDefaults.standard
    private var lockGeneration=0
    private let writeLogin:@Sendable (AccountVault.Accounts) throws ->Void
    init(writeLogin:@escaping @Sendable (AccountVault.Accounts) throws ->Void = {try DeviceLogin.replace($0)}) {
        self.writeLogin=writeLogin
    }
    func refreshAccounts(manual:Bool=false) async -> AccountVault.Accounts {
        guard !busy, UIApplication.shared.isProtectedDataAvailable else {return .init()}
        var active=locked ? session:list
        if locked && defaults.bool(forKey:DeviceLogin.option) {
            let stored=await Task.detached {DeviceLogin.read()}.value
            if let stored {active=stored}
            guard !busy, UIApplication.shared.isProtectedDataAvailable else {return .init()}
            if manual && active.trackers==nil {active.trackers=session.trackers}
        }
        return active.forRefresh(defaults.object(forKey:"auto.OpenReview") as? Bool ?? true,
            defaults.object(forKey:"auto.IEEE") as? Bool ?? true,
            manual || (defaults.object(forKey:"auto.Elsevier") as? Bool ?? true),defaults.object(forKey:"auto.Springer Nature") as? Bool ?? true, defaults.object(forKey:"auto.Taylor & Francis") as? Bool ?? true, defaults.object(forKey:"auto.Wiley") as? Bool ?? true)
    }
    @Published var busy=false
    @Published var status=""
    var locked:Bool {vault == nil && FileManager.default.fileExists(atPath:AccountVault.location.path)}
    var biometrics:Bool {UserDefaults.standard.bool(forKey:"biometric")}
    func lock(){
        lockGeneration &+= 1
        if vault != nil { list = .init(); vault=nil }
    }
    func unlock(_ password:String?, completion:@escaping ()->Void){
        guard !busy, locked else {return}
        let generation=lockGeneration,writeLogin=self.writeLogin
        busy=true
        Task {
            defer {busy=false}
            do {
                let loaded=try await Task.detached {
                    let text=try password ?? Biometric.unlock()
                    return try AccountVault.unlock(text,at:AccountVault.location)
                }.value
                guard generation==lockGeneration else {return}
                let automatic=loaded.1.forRefresh(defaults.object(forKey:"auto.OpenReview") as? Bool ?? true,
                    defaults.object(forKey:"auto.IEEE") as? Bool ?? true, defaults.object(forKey:"auto.Elsevier") as? Bool ?? true, defaults.object(forKey:"auto.Springer Nature") as? Bool ?? true, defaults.object(forKey:"auto.Taylor & Francis") as? Bool ?? true, defaults.object(forKey:"auto.Wiley") as? Bool ?? true)
                var warning=""
                if defaults.bool(forKey:DeviceLogin.option) {
                    do {try await Task.detached {try writeLogin(automatic)}.value}
                    catch {warning="已解锁，本机自动登录授权暂不可用。"}
                }
                guard generation==lockGeneration else {return}
                session=defaults.bool(forKey:DeviceLogin.option) && warning.isEmpty ? .init():automatic
                // Manual-only links are available after unlocking, never enrolled for background use.
                session.trackers=loaded.1.trackers
                vault=loaded.0;list=loaded.1;status=warning;completion()
            }catch{if generation==lockGeneration {status=error.localizedDescription}}
        }
    }
    func save(_ accounts:AccountVault.Accounts,remember:Bool,pass:String,face:Bool,settings:RefreshSettings,deviceLogin:Bool,completed:@escaping ()->Void){
        guard !busy,!locked else {return}
        let generation=lockGeneration,writeLogin=self.writeLogin
        let old=vault,previous=list,biometricsEnabled=biometrics
        let automatic=accounts.forRefresh(settings.review,settings.ieee,settings.trackers,settings.springer,settings.taylor,settings.wiley)
        busy=true
        let hadDeviceLogin=defaults.bool(forKey:DeviceLogin.option)
        let enableDevice=remember && !accounts.empty && deviceLogin
        Task {
            defer {busy=false}
            do {
                let saved=try await Task.detached { ()throws->AccountVault? in
                    if !remember || accounts.empty {
                        try old?.remove()
                        return nil
                    }
                    let next: AccountVault
                    if let old,pass.isEmpty {next=old}
                    else {next=try AccountVault.create(pass,at:AccountVault.location,replacing:old)}
                    let result=try next.saving(accounts)
                    var location=AccountVault.location
                    var flags=URLResourceValues()
                    flags.isExcludedFromBackup=true
                    try? location.setResourceValues(flags)
                    try? FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:location.path)
                    return result
                }.value
                // The encrypted file is now committed. Do not put decrypted
                // fields back on screen if the editor was locked meanwhile.
                if generation==lockGeneration || saved==nil {vault=saved;list=accounts}
                else {vault=nil;list = .init()}
                settings.commit(previous,accounts,to:defaults)
                session=enableDevice ? .init():automatic
                session.trackers=accounts.trackers
                defaults.set(false,forKey:DeviceLogin.option)
                var warnings=[String]()
                if enableDevice {
                    do {
                        try await Task.detached {try writeLogin(automatic)}.value
                        defaults.set(true,forKey:DeviceLogin.option)
                    }catch{
                        session=automatic
                        session.trackers=accounts.trackers
                        warnings.append(error.localizedDescription)
                        if hadDeviceLogin {
                            do {try await Task.detached {try DeviceLogin.remove()}.value}
                            catch {warnings.append(error.localizedDescription)}
                        }
                    }
                }else if hadDeviceLogin {
                    do {try await Task.detached {try DeviceLogin.remove()}.value}
                    catch {warnings.append(error.localizedDescription)}
                }
                let enable=saved != nil && face
                do {
                    if enable && !pass.isEmpty {try Biometric.enroll(pass)}
                    else if biometricsEnabled && !enable {try Biometric.forget()}
                    defaults.set(enable,forKey:"biometric")
                }catch {
                    defaults.set(false,forKey:"biometric")
                    warnings.append(error.localizedDescription)
                }
                guard generation==lockGeneration else {return}
                status=warnings.isEmpty ? "" : "账号设置已保存。"+warnings.joined(separator:" ")
                if warnings.isEmpty {completed()}
            }catch {if generation==lockGeneration {status=error.localizedDescription}}
        }
    }
}
struct LoginFields:View {
    let name:String
    @Binding var login:String
    @Binding var password:String
    @Binding var automatic:Bool
    @Binding var alias:String
    @State private var reveal=false
    var body:some View {
        Section(name){
            TextField("备注（可选）",text:$alias)
            TextField("账号或邮箱",text:$login).textContentType(.username).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            HStack{
                if reveal {TextField("密码",text:$password).textInputAutocapitalization(.never).autocorrectionDisabled()}
                else {SecureField("密码",text:$password).textContentType(.password)}
                Button {reveal.toggle()} label:{Image(systemName:reveal ? "eye.slash":"eye")}.buttonStyle(.borderless)
                    .accessibilityLabel(reveal ? "隐藏密码":"显示密码")
            }
            Toggle("自动登录",isOn:$automatic)
            if !login.isEmpty || !password.isEmpty {Button("删除本机账号",role:.destructive){login="";password="";alias="";reveal=false}}
        }
    }
}
private struct AdditionalLogin:Identifiable {
    var id=UUID()
    var portal:Portal
    var user="", password="", alias=""
    var enabled=true
}
struct AccountSheet: View {
    @State private var extra=[AdditionalLogin]()
    @State private var snName=""
    @State private var snPass=""
    @State private var orAlias=""
    @State private var ieeeAlias=""
    @State private var snAlias=""
    @State private var snAuto=true
    @State private var tf=AdditionalLogin(portal:.taylor)
    @State private var wi=AdditionalLogin(portal:.wiley)
    @ObservedObject var store:Credentials
    let resume:Bool
    let textScale:CGFloat
    var close:(Bool)->Void
    @State private var orName=""
    @State private var orPass=""
    @State private var ieeeName=""
    @State private var ieeePass=""
    @State private var pin=""
    @State private var again=""
    @State private var unlock=""
    @State private var remember=true
    @State private var face=false
    @State private var deviceLogin=false
    @State private var orAuto=true
    @State private var ieeeAuto=true
    @State private var interval=30
    @State private var acceptCookies=false
    @State private var trackers=[UUID]()
    @State private var trackingLink=""
    @State private var trackAutomatically=true
    private func addTracker()->Bool {
        guard let link=ElsevierLinks.destination(trackingLink),let id=TrackerRun.identifier(link.absoluteString) else {
            store.status="定时刷新需要邮件追踪链接或追踪码。按稿号查询或期刊后台请用设置中的「Elsevier 单次读取」。";return false
        }
        guard !trackers.contains(id) else {store.status="已添加这篇稿件";trackingLink="";return false}
        trackers.append(id)
        trackingLink=""
        store.status=""
        return true
    }
    private let defaults=UserDefaults.standard
    private func load(){
        orName=store.list.review?.account ?? "";orPass=store.list.review?.password ?? ""
        ieeeName=store.list.ieee?.account ?? "";ieeePass=store.list.ieee?.password ?? ""
        func draft(_ portal:Portal,_ secret:AccountSecret?) -> AdditionalLogin {
            AdditionalLogin(portal:portal,user:secret?.account ?? "",password:secret?.password ?? "",
                alias:store.list.aliases?[portal.key] ?? "",enabled:defaults.object(forKey:"auto."+portal.rawValue) as? Bool ?? true)
        }
        tf=draft(.taylor,store.list.taylor)
        wi=draft(.wiley,store.list.wiley)
        snName=store.list.springer?.account ?? "";snPass=store.list.springer?.password ?? ""
        snAuto=defaults.object(forKey:"auto.Springer Nature") as? Bool ?? true
        orAlias=store.list.aliases?["openReview"] ?? ""
        ieeeAlias=store.list.aliases?["ieee"] ?? ""
        snAlias=store.list.aliases?["springer"] ?? ""
        extra=(store.list.extras ?? []).map{AdditionalLogin(id:$0.profile.id,portal:$0.profile.portal,user:$0.secret.account,password:$0.secret.password,alias:$0.profile.alias,enabled:$0.profile.enabled)}
        orAuto=defaults.object(forKey:"auto.OpenReview") as? Bool ?? true
        ieeeAuto=defaults.object(forKey:"auto.IEEE") as? Bool ?? true
        interval=RefreshSchedule(defaults:defaults).minutes
        trackers=store.list.trackers ?? []
        trackAutomatically=defaults.object(forKey:"auto.Elsevier") as? Bool ?? true
        face=store.biometrics
        deviceLogin=defaults.bool(forKey:DeviceLogin.option)
        acceptCookies=defaults.bool(forKey:CookieChoice.key)
        remember=store.vault != nil || store.list.empty
        unlock="";pin="";again=""
    }
    private func apply(_ sync:Bool){
        let a=orName.trimmingCharacters(in:.whitespacesAndNewlines),b=ieeeName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard a.isEmpty==orPass.isEmpty,b.isEmpty==ieeePass.isEmpty else {store.status="请完整填写账号和密码，或清空该平台的两栏。";return}
        if !trackingLink.isEmpty && !addTracker(){return}
        let c=snName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard c.isEmpty==snPass.isEmpty else {store.status="请补全 Springer Nature 账号或密码";return}
        let d=tf.user.trimmingCharacters(in:.whitespacesAndNewlines), e=wi.user.trimmingCharacters(in:.whitespacesAndNewlines)
        guard d.isEmpty==tf.password.isEmpty,e.isEmpty==wi.password.isEmpty else {store.status="请完整填写投稿账号和密码，或清空该平台的两栏。";return}
        var seen=Set(["openReview|"+a.lowercased(),"ieee|"+b.lowercased(),"springer|"+c.lowercased(),"taylor|"+d.lowercased(),"wiley|"+e.lowercased()])
        var profiles=[AccountVault.Extra]()
        for draft in extra {
            let user=draft.user.trimmingCharacters(in:.whitespacesAndNewlines)
            if user.isEmpty && draft.password.isEmpty { continue }
            guard !user.isEmpty,!draft.password.isEmpty else {store.status="请补全 "+draft.portal.rawValue+" 账号和密码";return}
            guard seen.insert(draft.portal.key+"|"+user.lowercased()).inserted else {store.status=draft.portal.rawValue+" 账号重复";return}
            let prior=store.list.extras?.first{$0.profile.id==draft.id}
            let id=prior != nil && prior?.secret.account != user ? UUID():draft.id
            let p=AccountVault.Profile(id:id,portal:draft.portal,name:user,alias:String(draft.alias.prefix(32)),enabled:draft.enabled)
            profiles.append(.init(profile:p,secret:.init(account:user,password:draft.password)))
        }
        let aliases=["openReview":orAlias,"ieee":ieeeAlias,"springer":snAlias,"taylor":tf.alias,"wiley":wi.alias].filter{!$0.value.isEmpty}.mapValues{String($0.prefix(32))}
        let accounts=AccountVault.Accounts(review:a.isEmpty ? nil:AccountSecret(account:a,password:orPass),
                                           ieee:b.isEmpty ? nil:AccountSecret(account:b,password:ieeePass),
                                           springer:c.isEmpty ? nil:.init(account:c,password:snPass),
                                           taylor:d.isEmpty ? nil:.init(account:d,password:tf.password),
                                           wiley:e.isEmpty ? nil:.init(account:e,password:wi.password),
                                           extras:profiles.isEmpty ? nil:profiles,aliases:aliases.isEmpty ? nil:aliases,
                                           trackers:trackers.isEmpty ? nil:trackers)
        if remember && !accounts.empty {
            if pin != again {store.status="两次输入的 App 密码不同";return}
            if face && !store.biometrics && pin.isEmpty {store.status="首次启用生物识别，请设置并确认 App 密码。";return}
        }
        let settings=RefreshSettings(review:orAuto,ieee:ieeeAuto,trackers:trackAutomatically,cookies:acceptCookies,interval:interval,springer:snAuto,taylor:tf.enabled,wiley:wi.enabled)
        store.save(accounts,remember:remember,pass:pin,face:face,settings:settings,deviceLogin:deviceLogin){
            close(sync)
        }
    }
    var body:some View {
        NavigationStack {
            Form {
                if store.locked {
                    Section(resume ? "授权本机自动登录" : "查看或修改账号"){
                        SecureField("PaperDeck 的 App 密码",text:$unlock)
                        Button("解锁"){store.unlock(unlock){if resume{close(true)}else{load()}}}
                        if store.biometrics {Button("使用 Face ID 或 Touch ID"){store.unlock(nil){if resume{close(true)}else{load()}}}}
                    }
                }else{
                    LoginFields(name:"OpenReview",login:$orName,password:$orPass,automatic:$orAuto,alias:$orAlias)
                    LoginFields(name:"IEEE",login:$ieeeName,password:$ieeePass,automatic:$ieeeAuto,alias:$ieeeAlias)
                    LoginFields(name:"Springer Nature",login:$snName,password:$snPass,automatic:$snAuto,alias:$snAlias)
                    LoginFields(name:"Taylor & Francis",login:$tf.user,password:$tf.password,automatic:$tf.enabled,alias:$tf.alias)
                    LoginFields(name:"Wiley",login:$wi.user,password:$wi.password,automatic:$wi.enabled,alias:$wi.alias)
                    ForEach($extra){ $row in
                        LoginFields(name:row.portal.rawValue+" · "+(row.alias.isEmpty ? "附加账号":row.alias),login:$row.user,password:$row.password,automatic:$row.enabled,alias:$row.alias)
                    }.onDelete {extra.remove(atOffsets:$0)}
                    Menu("＋ 添加账号"){
                        ForEach(Portal.managed,id:\.self){ p in
                            Button(p.rawValue){extra.append(AdditionalLogin(portal:p))}
                        }
                    }
                    Section("Elsevier 追踪链接"){
                        SecureField("粘贴邮件中的追踪链接或追踪码",text:$trackingLink)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("添加链接"){_ = addTracker()}.disabled(trackingLink.isEmpty)
                        ForEach(trackers,id:\.self){ id in
                            HStack{
                                Text("追踪链接 · …"+id.uuidString.suffix(6))
                                Spacer()
                                Button("移除",role:.destructive){trackers.removeAll{$0==id}}
                                    .buttonStyle(.borderless)
                            }
                        }
                        if !trackers.isEmpty {Toggle("跟随定时刷新",isOn:$trackAutomatically)}
                        Text("每篇稿件添加一次。移除链接后保留已导入的记录。链接不随投稿备份导出。").font(.footnote)
                    }
                    Section("网站提示"){
                        Toggle("自动接受 Cookie",isOn:$acceptCookies)
                        Text("在支持的投稿网站选择接受全部 Cookie，可能包含统计和广告用途。验证码和服务条款仍由你本人确认。").font(.footnote)
                    }
                    Section("本机保护"){
                        Toggle("用 App 密码加密保存",isOn:$remember)
                        if remember {
                            SecureField(store.vault==nil ? "设置 App 密码，至少 4 个字符":"更改 App 密码，留空保持原密码",text:$pin)
                            SecureField("确认 App 密码",text:$again)
                            Toggle("本机解锁时自动登录",isOn:$deviceLogin)
                            Text("为开启自动登录的平台和自动追踪链接在本机钥匙串中保留凭据。打开和刷新无需 App 密码，查看或修改账号仍需验证。").font(.footnote)
                            Toggle("Face ID 或 Touch ID 解锁",isOn:$face)
                            Text("建议使用较长的独立密码。启用生物识别后，解锁凭据仅保存在此设备的受保护钥匙串中。").font(.footnote)
                        }else{Text("保存后移除加密文件，仅本次运行可用。").font(.footnote)}
                        if store.vault != nil {Button("立即锁定"){store.lock();close(false)}}
                    }
                    Picker("前台刷新",selection:$interval){
                        Text("仅手动").tag(0)
                        ForEach([15,30,60,120],id:\.self){Text("\($0) 分钟").tag($0)}
                    }
                    Button("仅保存"){apply(false)}
                }
                if store.busy {ProgressView()}
            }.disabled(store.busy)
            .safeAreaInset(edge:.bottom){if !store.status.isEmpty{Text(store.status).font(.footnote).foregroundColor(.orange).padding().background(.regularMaterial)}}
            .navigationTitle("账号与自动登录").navigationBarTitleDisplayMode(.inline)
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("关闭"){close(false)}.disabled(store.busy)}
                ToolbarItem(placement:.confirmationAction){if !store.locked{Button("保存并刷新"){apply(true)}.disabled(store.busy)}}
            }
        }.transformEnvironment(\.dynamicTypeSize){$0=$0.paperDeckSize(textScale)}
        .tint(Color(red:1,green:0.51,blue:0.7)).onAppear{store.status="";load()}.interactiveDismissDisabled(store.busy).onDisappear{store.lock()}
    }
}
