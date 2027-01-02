import SwiftUI
import Combine
import WebKit

// Primary slots keep their original website data stores and disk paths. Only
// the random profile ID (never a login name) identifies additional stores.
@MainActor final class AccountDeck {
    static var current:AccountDeck?
    let publishers:PublisherStores
    let review:PaperStore, cmt:PaperStore, ieee:IEEEStore, springer:IEEEStore
    private(set) var reviews=[PaperStore](), journals=[IEEEStore]()
    private let accountFile:URL
    private let sessionUnlocked: () -> Bool
    private var names:AccountVault.Names?
    private var observations=[AnyCancellable]()
    private var changes=[AnyCancellable]()
    private var filter=[Portal:UUID]()
    private var running=Set<Portal>()
    var busy:Bool { cmt.refreshing || !running.isEmpty || reviews.contains(where:\.refreshing) || journals.contains(where:\.refreshing) }
    var extras:[any SubmissionRemoving] { reviews.map{$0 as any SubmissionRemoving}+journals.map{$0 as any SubmissionRemoving} }
    var extraLogins:[PortalLogin] {[cmt.login]+reviews.map(\.login)+journals.map(\.login)}
    var extraStatuses:[SubmissionRefreshStatus] {conferenceStores.dropFirst().map(\.status)+journals.map(\.status)}
    var visibleLogin:Bool { extraLogins.contains(where:\.visible) }
    // The primary store exists even without an account so the user can open
    // CMT. A saved account with startup refresh turned off still owns its papers.
    var primaryCMTAttached:Bool { cmt.connected || names?.cmt != nil }
    var conferenceStores:[PaperStore] {
        (primaryCMTAttached ? [review,cmt] : [review]) + reviews
    }
    var hasCMTConnection:Bool {
        ([cmt]+reviews).contains { $0.login.portal == .cmt && selected($0.login) && $0.connected }
    }
    init(_ r:PaperStore,_ i:IEEEStore,_ s:IEEEStore,_ publishers:PublisherStores, cmt:PaperStore?=nil,
         accountFile:URL=AccountVault.location, sessionUnlocked:@escaping () -> Bool = { MacAutoLogin.unlocked }) {
        self.accountFile=accountFile
        self.sessionUnlocked=sessionUnlocked
        self.publishers=publishers
        review=r; ieee=i; springer=s
        self.cmt=cmt ?? PaperStore.cmtStore()
        self.cmt.objectWillChange.sink { [weak self] in self?.review.objectWillChange.send() }.store(in:&changes)
        reload([])
        NotificationCenter.default.publisher(for:.init("PaperDeck.profiles")).sink { [weak self] n in
            self?.reload(n.object as? [UUID] ?? [])
        }.store(in:&changes)
        NotificationCenter.default.publisher(for:.init("PaperDeck.trackedNameChanged")).sink { [weak self] _ in
            self?.cmt.reassignAuthors()
            self?.reviews.forEach{$0.reassignAuthors()}
            self?.journals.forEach{$0.reassignAuthors()}
        }.store(in:&changes)
    }
    func changed() {
        review.objectWillChange.send()
        ieee.objectWillChange.send()
        springer.objectWillChange.send()
    }
    private func reload(_ retry:[UUID]) {
        let file=accountFile
        let index=AccountVault.Names.read(at:file)
        if index == nil && FileManager.default.fileExists(atPath:file.path) {return}
        let profiles=index?.extras ?? []
        let old=reviews.map(\.login)+journals.map(\.login)
        for login in old where !profiles.contains(where:{$0.id==login.accountID}) {
            login.hide()
            login.disable()
            if let id=login.accountID {
                Task { @MainActor in
                    let data=WKWebsiteDataStore(forIdentifier:id)
                    await data.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast)
                }
                if filter[login.portal]==id {filter[login.portal]=nil}
            }
        }
        observations.removeAll()
        let previous=reviews, prior=journals
        reviews=[]; journals=[]; names=index
        if !primaryCMTAttached && filter[.cmt] == Portal.cmt.storeID { filter[.cmt]=nil }
        var start=Set<UUID>()
        var seen=Set(Portal.tracked.map(\.storeID))
        for p in profiles where seen.insert(p.id).inserted {
            let url=file.deletingLastPathComponent().appendingPathComponent("Profiles/"+p.id.uuidString+".json")
            let login:PortalLogin
            if p.portal == .openReview || p.portal == .cmt {
                let store=previous.first{$0.login.accountID==p.id && $0.login.portal==p.portal} ?? PaperStore(seed:.init(date:"尚未同步",venues:[]),cache:url,accountID:p.id,portal:p.portal)
                reviews.append(store);login=store.login
                store.objectWillChange.sink{[weak self] in self?.review.objectWillChange.send()}.store(in:&observations)
            } else {
                let store=prior.first{$0.login.accountID==p.id && $0.login.portal==p.portal} ?? IEEEStore(portal:p.portal,cache:url,accountID:p.id)
                journals.append(store);login=store.login
                store.objectWillChange.sink{[weak self] in self?.changed()}.store(in:&observations)
            }
            login.profileCaption=p.alias.isEmpty ? "账号 "+String(logins(p.portal).count):p.alias
            if !p.enabled {login.disable()}
            else if !login.enabled || retry.contains(p.id) {login.enable()}
            if p.enabled && (retry.contains(p.id) || (!old.isEmpty && !old.contains(where:{$0.accountID==p.id}))) {start.insert(p.id)}
        }
        changed()
        if !start.isEmpty {refresh(.edited(start))}
    }
    enum Reason {case manual,startup,hourly,edited(Set<UUID>)}
    func refresh(_ reason:Reason, now:Date = Date()) {
        for site in Portal.tracked where !running.contains(site) {
            let list=logins(site)
            running.insert(site)
            Task { @MainActor in
                defer {running.remove(site);changed()}
                let round=SubmissionAlertHistory.Round()
                for login in list {
                    guard logins(site).contains(where:{$0 === login}) else {continue}
                    let r=([review,cmt]+reviews).first{$0.login === login}
                    let j=([ieee,springer]+publishers.stores+journals).first{$0.login === login}
                    @MainActor func syncing()->Bool {r?.refreshing == true || j?.refreshing == true}
                    if syncing() {
                        while syncing() {try? await Task.sleep(for:.milliseconds(250))}
                        continue
                    }
                    guard !login.limited, !login.savingPreferences else {continue}
                    let quiet:Bool
                    var retrying = false
                    let sessionRefresh=login.dashboardConnected && login.accountID==nil && j?.automaticRefresh == true
                    if site.usesAuthorDashboard, case .hourly=reason, !(login.enabled || sessionRefresh) { continue }
                    switch reason {
                    case .manual:
                        guard r?.connected == true || j?.active == true || login.accountID != nil else {continue}
                        quiet=false
                    case .hourly:
                        guard SubmissionClock.enabled(), !Preferences.editingSecrets, NSApp.modalWindow == nil,
                              let clock = r?.clock ?? j?.clock,
                              let job = clock.background(at:now, pending:login.pendingRetry),
                              login.enabled || sessionRefresh || (list.count==1 && (r?.connected == true || j?.active == true)) else {continue}
                        retrying = job == .retry
                        quiet=true
                    case .startup:guard login.enabled || sessionRefresh else {continue}; quiet=true
                    case .edited(let ids):guard let id=login.accountID,ids.contains(id),login.enabled else {continue};quiet=true
                    }
                    if quiet && (login.paused || login.visible || !sessionUnlocked()) {continue}
                    let alerts=r?.alerts ?? j?.alerts
                    alerts?.round=round
                    defer {alerts?.round=nil}
                    r?.refresh(quiet:quiet,retrying:retrying);j?.refresh(quiet:quiet,retrying:retrying)
                    while syncing() {try? await Task.sleep(for:.milliseconds(250))}
                }
            }
        }
        changed()
    }
    private func logins(_ portal:Portal)->[PortalLogin] {
        if portal == .openReview || portal == .cmt {return conferenceStores.map(\.login).filter{$0.portal==portal}}
        return ([ieee,springer]+publishers.stores+journals).map(\.login).filter{$0.portal==portal}
    }
    func selected(_ login:PortalLogin)->Bool {
        guard let id=filter[login.portal] else {return true}
        return id == (login.accountID ?? login.portal.storeID)
    }
    private func status(of login:PortalLogin) -> SubmissionRefreshStatus {
        if let item=([review,cmt]+reviews).first(where:{$0.login===login}) {return item.status}
        return ([ieee,springer]+publishers.stores+journals).first(where:{$0.login===login})?.status ?? .idle
    }
    func open(_ portal:Portal, issue:SubmissionIssue? = nil) {
        let options=logins(portal).filter(selected)
        // Opening the recovery link on an aggregate must not interrupt a healthy account.
        let target = issue.flatMap { desired in options.first { status(of:$0).issue == desired } } ?? options.first
        if let match=conferenceStores.first(where:{$0.login === target}) {match.connect()}
        else if portal == .cmt { cmt.connect() }
        else {([ieee,springer]+publishers.stores+journals).first{$0.login === target}?.connect()}
    }
    func label(_ login:PortalLogin)->String {
        if let p=names?.extras?.first(where:{$0.id==login.accountID}) {return p.alias.isEmpty ? p.name:p.alias}
        return names?.aliases?[login.portal.key] ?? "主账号"
    }
    func nextRetry(_ portal:Portal) -> SubmissionRetry? {
        logins(portal).filter(selected).compactMap(\.pendingRetry).min { $0.earliest < $1.earliest }
    }
    func status(_ portal:Portal, fallback:SubmissionRefreshStatus)->SubmissionRefreshStatus {
        let list=logins(portal)
        guard !list.isEmpty else {return .idle}
        if list.count == 1 && list[0].accountID == nil {return fallback}
        let options=list.filter(selected)
        let rows=options.map { status(of:$0) }
        if rows.count==1 {return rows[0]}
        if let active=rows.first(where:{if case .running=$0 {return true};return false}) {return active}
        let failed = rows.filter { $0.failureMessage != nil }
        if let first = failed.min(by: { ($0.issue ?? .other).rawValue < ($1.issue ?? .other).rawValue }),
           let message = first.failureMessage {
            return .partial("\(failed.count) 个账号异常 · " + message + " · 可在账号菜单查看")
        }
        if rows.contains(where: { if case .retryReady = $0 {return true}; return false }) {return .retryReady}
        return rows.first(where:{if case .succeeded=$0 {return true};return false}) ?? fallback
    }
    func state(_ login:PortalLogin)->String {
        let status = status(of:login)
        switch status {
        case .failed,.partial,.retryReady,.running:return " · " + status.panelState.rawValue
        case .succeeded:return " · 已刷新"
        default:return ""
        }
    }
    @ViewBuilder var picker:some View {
        if !reviews.isEmpty || !journals.isEmpty {
            HStack {
                ForEach(Portal.managed,id:\.self) { portal in
                    let options=self.logins(portal)
                    if options.count>1 {
                        let choice=options.first{self.selected($0)}
                        Menu {
                            Button("全部账号"){self.filter[portal]=nil;self.changed()}
                            ForEach(options.indices,id:\.self){ i in
                                let login=options[i]
                                Button(self.label(login)+self.state(login)){
                                    self.filter[portal]=login.accountID ?? portal.storeID;self.changed()
                                }
                            }
                            Divider()
                            Button("打开当前账号官网"){self.open(portal)}.disabled(self.filter[portal]==nil)
                        } label:{
                            Text(portal.rawValue+" · "+(self.filter[portal]==nil ? "全部 \(options.count)" : choice.map(self.label) ?? "")).lineLimit(1)
                        }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }.font(.caption).foregroundStyle(accent)
        }
    }
    static func merged(_ snapshots:[Snapshot])->Snapshot {
        let sorted=snapshots.sorted{$0.date>$1.date}
        var venues=[Venue]()
        for s in sorted {
            for v in s.venues {
                guard let i=venues.firstIndex(where:{$0.identity==v.identity}) else {venues.append(v);continue}
                guard let rows=v.papers else {continue}
                var seen=Set(venues[i].papers?.map(\.number) ?? [])
                venues[i].papers=(venues[i].papers ?? [])+rows.filter{seen.insert($0.number).inserted}
            }
        }
        return .init(date:sorted.first(where:{$0.date != "尚未同步"})?.date ?? "尚未同步",venues:venues)
    }
    static func merged(_ snapshots:[IEEESnapshot])->IEEESnapshot? {
        let sorted=snapshots.sorted{$0.date>$1.date}
        guard var result=sorted.first else {return nil}
        var rows=[IEEEManuscript](), indexes=[String:Int]()
        for p in sorted.flatMap(\.manuscripts) {
            if let i=indexes[p.attemptID] {
                if rows[i].retained==true && p.retained != true {rows[i]=p}
            } else {indexes[p.attemptID]=rows.count;rows.append(p)}
        }
        if sorted.count>1 {rows.sort{($0.submittedAt ?? 0)>($1.submittedAt ?? 0)}}
        result.manuscripts=rows
        return result
    }
}
extension PaperStore {
    func combined(_ filtered:Bool=false)->Snapshot {
        guard let group=AccountDeck.current,group.review===self else {return snapshot}
        let sets=group.conferenceStores.filter{!filtered || group.selected($0.login)}.map(\.snapshot)
        return AccountDeck.merged(sets)
    }
    func platformSnapshot(_ site:Portal)->Snapshot {
        guard let group=AccountDeck.current, group.review===self else {
            return login.portal==site ? snapshot : Snapshot(date:"尚未同步",venues:[])
        }
        let slots=group.conferenceStores.filter{$0.login.portal==site && group.selected($0.login)}
        return AccountDeck.merged(slots.map(\.snapshot))
    }
    var displayStatus:SubmissionRefreshStatus {AccountDeck.current?.status(login.portal,fallback:status) ?? status}
    var displaySnapshot:Snapshot {combined(true)}
}
extension IEEEStore {
    func combined(_ filtered:Bool=false)->IEEESnapshot? {
        guard let group=AccountDeck.current,login.accountID==nil else {return snapshot}
        return AccountDeck.merged(([self]+group.journals).filter{$0.login.portal==login.portal && (!filtered || group.selected($0.login))}.compactMap(\.snapshot))
    }
    var displayStatus:SubmissionRefreshStatus {AccountDeck.current?.status(login.portal,fallback:status) ?? status}
    var displaySnapshot:IEEESnapshot? {combined(true)}
}

struct ReadingScale:ViewModifier {
    @AppStorage("paperTextScale") private var percent=100
    func body(content:Content)->some View {
        let scale=CGFloat(min(150,max(80,percent)))/100
        GeometryReader { proxy in
            content.frame(width:proxy.size.width/scale,height:proxy.size.height/scale,alignment:.topLeading)
                .scaleEffect(scale,anchor:.topLeading)
        }
    }
}
