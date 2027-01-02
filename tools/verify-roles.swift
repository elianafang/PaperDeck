import Foundation
// Run with the same model structs as the app. Never contacts a portal.
func verifyRoles() {
    #if !LOCAL_WIDGET
    verifySubmissionNotices()
    do {
        let code=UUID().uuidString
        let url="https://track.authorhub.elsevier.com/?uuid="+code
        let canonical=ElsevierLinks.query
        let safe="https://nam01.safelinks.protection.outlook.com/?url="+url.addingPercentEncoding(withAllowedCharacters:.alphanumerics)!+"&data=discard"
        for value in [code,url,safe,"追踪链接 <"+url+">",url+"&ref=discard"] {
            precondition(ElsevierLinks.destination(value)==nil)
        }
        let cn="https://webapps.elsevier.cn/st-wechat/manuscript-status?id=example_8"
        let em="https://www.editorialmanager.com/demo/"
        precondition(ElsevierLinks.destination(cn+"&utm_source=query")?.absoluteString==cn)
        precondition(ElsevierLinks.destination(em+"l.asp?i=discard")?.absoluteString==em)
        for bad in [url+"&uuid="+code, safe+"&url="+url,cn+"&id=2",cn+"%2Ftest","http"+url.dropFirst(5),
                    "https://evil.invalid/?uuid="+code,"https://user@"+url.dropFirst(8),url+" "+cn,
                    "https://www.editorialmanager.com.evil.invalid/demo/","https://track.authorhub.elsevier.com:8443/?uuid="+code] {
            precondition(ElsevierLinks.destination(bad)==nil)
        }
        func paper(_ number:String,_ journal:String,_ status:String="Under Review")->ElsevierPaper {
            ElsevierPaper(title:"Example "+number,status:status,number:number,publication:journal,
                firstAuthor:nil,correspondingAuthor:nil,submittedOn:"2026-01-20",reviewsCompleted:nil,
                reviewsAccepted:nil,reviewsInvited:nil,lastReviewActivity:nil)
        }
        let first=paper("P-01","Journal")
        let email=ElsevierEntry(trackingURL:canonical,paper:first)
        let next=ElsevierStore.combining([email],rows:[paper("P-01","DEMO","Accepted"),paper("P-02","DEMO"),paper("P-03","DEMO")],from: URL(string:em)!)
        precondition(next.count==3 && Set(next.map(\.id)).count==3)
        precondition(next.first?.trackingURL.absoluteString==em && next.first?.paper?.category == .accepted && first.submissionDate != nil)
        let cnOnly=ElsevierStore.combining(next,rows:[paper("P-03","DEMO","With Editor")],from: URL(string:cn)!)
        precondition(cnOnly.count==3 && cnOnly.last?.paper?.status=="With Editor")
        let upgrade=ElsevierStore.combining([ElsevierEntry(trackingURL:URL(string:em)!,paper:paper("P-01","DEMO"))],
            rows:[first],from:canonical)
        precondition(upgrade.count==1 && upgrade.first?.trackingURL==canonical && upgrade.first?.paper?.seriesID==first.seriesID)
        let revision=ElsevierStore.combining(cnOnly,rows:[paper("P-03R1","DEMO")],from:URL(string:cn)!)
        let older=ElsevierStore.combining(revision,rows:[paper("P-03","DEMO")],from:URL(string:em)!)
        precondition(older.count==3 && older.last?.paper?.revision==1)
        print("PASS Elsevier trusted routes, local unwrapping, duplicates, manual import, revisions and disabled legacy links")
    }
    do {
        let broker=URL(string:"https://usermanagement.chronoshub.tech/")!
        precondition(Portal.ieee.permits(broker) && !Portal.ieee.passwordPage(broker))
        precondition(!Portal.ieee.permits(URL(string:"https://other.chronoshub.tech/")!))
        precondition(!Portal.ieee.permits(URL(string:"http://usermanagement.chronoshub.tech/")!))
        let before=(1...28).map { IEEEManuscript(number:"ABC-000"+String($0),title:"Paper "+String($0),status:"Under Review",publication:"Journal",overview:nil) }
        let subset=Array(before.prefix(6))
        let merged=try! IEEEStore.mergedPublishingRows(subset,previous:before)
        precondition(merged.count==28 && merged.filter{$0.retained==true}.count==22)
        precondition((try! IEEEStore.mergedPublishingRows(before,previous:merged)).allSatisfy{$0.retained != true})
        precondition((try? IEEEStore.mergedPublishingRows([],previous:before))==nil)
        precondition((try? IEEEStore.mergedPublishingRows([before.last!],previous:subset))==nil)
        precondition((try? IEEEStore.mergedPublishingRows(subset+subset,previous:before))==nil)
        let a=SubmissionChange(number:"123",status:"Under Review")
        let b=SubmissionChange(number:"123",status:"Accepted")
        let c=SubmissionChange(number:"123",status:"Under Review",scores:["4/5"])
        precondition(SubmissionChange.differences([], [a]).isEmpty)
        precondition(SubmissionChange.differences([a], []).isEmpty)
        precondition(SubmissionChange.differences([a], [a]).isEmpty)
        precondition(SubmissionChange.differences([a], [b,b]).count==1)
        precondition(SubmissionChange.differences([a], [c]).count==1)
        print("PASS 28→6→28, account mismatch, duplicate IDs and notification changes")
    }
    do {
        let conference = Venue(name:"TheWebConf 2027",detail:"",console:"ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors",pending:3,withdrawn:0,rejected:1,papers:[
            Paper(number:"1",title:"Review pending",status:.pending,reviews:nil,averageRating:nil,submittedAt:500000),
            Paper(number:"2",title:"Scored",status:.pending,reviews:2,averageRating:"7.50",authorRoles:[.second],submittedAt:300000),
            Paper(number:"3",title:"Transfer",status:.pending,reviews:nil,averageRating:nil,submittedAt:100000),
            Paper(number:"4",title:"Old",status:.rejected,reviews:nil,averageRating:"5.50")])
        let arr = Venue(name:"ACL ARR",detail:"",console:"aclweb.org/ACL/ARR/2026/October/Authors",pending:1,withdrawn:0,rejected:0,papers:[
            Paper(number:"5",title:"Meta review",status:.pending,reviews:3,averageRating:"3.33",overallAssessments:["4"])])
        let journals = [IEEEManuscript(number:"MM-1",title:"Transfer",status:"Under Review",publication:"IEEE Transactions on Multimedia",overview:nil,submittedAt:600000),
                        IEEEManuscript(number:"2",title:"Journal",status:"Accepted",publication:"Springer",overview:nil,springer:true),
                        IEEEManuscript(number:"3",title:"Gone",status:"Withdrawn",publication:"IEEE",overview:nil)]
        let tracked = ElsevierPaper(title:"Tracked",status:"Under Review",number:"PR-1",publication:"PR",firstAuthor:nil,correspondingAuthor:nil,submittedOn:nil,reviewsCompleted:nil,reviewsAccepted:nil,reviewsInvited:nil,lastReviewActivity:nil)
        let idx = SubmissionIndex(venues:[conference,arr],ieee:journals,elsevier:[tracked])
        let papers = WidgetPapers(idx,venues:[conference,arr],journals:journals,trackers:[tracked])
        let preview = papers.preview()
        precondition(preview.listCount == papers.items.count)
        var old = journals[0]
        old.retained=true
        let pick=WidgetSelection([old.attemptID])
        let cachedPick=WidgetPapers(idx,venues:[],journals:[old],trackers:[]).preview(selection:pick)
        precondition(cachedPick.rows.count == 1 && cachedPick.rows[0].retained == true)
        let fresh=papers.preview(selection:pick)
        precondition(fresh.rows.count == 1 && fresh.rows[0].number == old.number && fresh.rows[0].retained == nil)
        print("PASS selected Publishing Portal paper retained and restored in sidebar")
        precondition(papers.all.count == idx.totals.total && papers.all.count == 6)
        precondition(preview.rows.count == 5 && preview.rows[0].rating=="7.50/10" && preview.rows[1].venue=="TMM")
        precondition(preview.rows[2].rating=="3.33/5" && preview.rows[2].assessment=="4/5")
        precondition(preview.rows[0].roles == ["second"] && preview.rows[0].submitted != nil)
        precondition(preview.rows[0].venueCount == 2 && preview.rows[0].sourceCount == 3)
        precondition(preview.rows[1].platform == "IEEE" && preview.rows[1].sourceCount == 1)
        precondition(preview.rows[2].zone == "时区未注明" && preview.rows[2].submitted == nil)
        precondition(preview.rows[2].schedule == "Rebuttal 11/24 – 11/30 | Notification 12/17 · 元评审")
        precondition(papers.all.filter{$0.title=="Transfer"}.count == 1 && papers.all[0].number=="MM-1")
        precondition(papers.all.contains{$0.title=="Tracked"} && papers.all.filter(\.accepted).count==1)
        let ids = papers.items.map(\.id)
        let ordered = [ids.last!, ids[0], ids[2], ids[3], ids[4]]
        var picks = WidgetSelection([ordered[0]] + ordered + [ids[1]])
        precondition(picks.ids == ordered)
        picks.toggle(ids[1])
        precondition(picks.ids == ordered)
        picks.move(ordered[1],by:-1)
        picks.move(ordered[1],by:-1)
        let chosen = papers.preview(selection: picks)
        precondition(chosen.listCount == papers.items.count)
        precondition(chosen.manual == true && chosen.rows.count == 5)
        precondition(chosen.rows.map(\.title) == [0,5,2,3,4].map { papers.items[$0].row.title })
        let reversed = WidgetPapers(idx, venues:[arr,conference],journals:journals.reversed(),trackers:[tracked])
        precondition(reversed.preview(selection:picks) == chosen)
        let stale = WidgetSelection(["missing"])
        precondition(papers.preview(selection:stale).rows.isEmpty)
        let mixed = papers.preview(selection:WidgetSelection(["missing",ids[2]]))
        precondition(mixed.rows.map(\.title) == [papers.items[2].row.title])
        let suite = "app.paperdeck.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        picks.save(to:defaults)
        precondition(WidgetSelection.load(from:defaults) == picks)
        for id in ordered { picks.toggle(id) }
        picks.save(to:defaults)
        precondition(papers.preview(selection:WidgetSelection.load(from:defaults)) == preview)
        let json = String(decoding:try! JSONEncoder().encode(chosen),as:UTF8.self)
        precondition(!ids.contains { json.contains($0) })
        print("PASS widget selection order, cap, persistence, missing papers, reset, and private IDs")
        print("PASS widget details, four platforms, deduplication, scores, preview limits")
    }
    func feed(_ name:String, _ count:Int=0, _ status:SubmissionRefreshStatus = .idle,
              records:Int?=nil, unresolved:Int=0) -> PanelFeed {
        PanelFeed(id:name,name:name,total:count,records:records ?? count,timestamp:"",status:status,unresolved:unresolved)
    }
    let empty=feed("Elsevier",0,.succeeded(nil)), archived=feed("Springer",records:2)
    let link=feed("Elsevier",unresolved:1)
    let data=[feed("OpenReview",2),feed("IEEE",1),empty,archived]
    precondition(PanelFeed.updates(data).map(\.id)==["OpenReview","IEEE"])
    precondition(!empty.showSection(filtered:false,showHistory:true))
    precondition(!archived.showSection(filtered:false,showHistory:false) && archived.showSection(filtered:false,showHistory:true))
    precondition(!archived.showSection(filtered:true,showHistory:true))
    precondition(link.showSection(filtered:false,showHistory:false) && !link.showSection(filtered:true,showHistory:false))
    let alerts=PanelFeed.updates(data + [feed("New",0,.running("…")),feed("Warning",0,.failed("!"))])
    precondition(alerts.prefix(2).map(\.id)==["Warning","New"] && alerts.count==4)
    precondition(PanelFeed.updates([empty,archived]).isEmpty)
    var zero = feed("CMT")
    zero.configured = true
    let details = PanelFeed.updates([feed("OpenReview",2,.succeeded("已复用登录")),
        feed("IEEE",1,.failed("会话已过期，请点 ↗ 手动登录后刷新")),
        feed("Wiley",1,.failed("要求安全验证，请点 ↗ 在官网完成")),
        feed("Springer",1,.failed("连接网站超时")),
        feed("Taylor",2,.running("正在验证登录…")),zero,
        feed("elsevier",1,.succeeded("已复查 1 篇")),feed("bmj",1,.succeeded())])
    precondition(details.map(\.loginState) == [.signIn,.verify,.network,.refreshing,.signedIn,.waiting,.synced,.synced])
    precondition(details.filter{$0.loginState.attention}.count == 3)
    precondition(details[1].refreshDetail.contains("安全验证") && details[4].refreshDetail.contains("已复用登录"))
    precondition(feed("elsevier",1,.running("请完成 Elsevier 安全验证")).loginState == .verify)
    precondition(feed("IEEE",1,.partial("本机 5 条 · 其中 1 条待核对")).loginState == .partial)
    let gateway = SubmissionRefreshStatus.failed("网站返回 HTTP 502")
    precondition(feed("IEEE",1,gateway).loginState.rawValue == "服务异常")
    precondition(feed("IEEE",1,gateway).refreshDetail == "刷新失败 · 网站返回 HTTP 502")
    precondition(feed("CMT",1,.partial("已核对 1/2 个会议 · 网络连接中断")).loginState == .network)
    precondition(feed("OpenReview",1,.partial("会议 · OpenReview 官方接口返回 HTTP 504")).loginState == .service)
    precondition(feed("Wiley",1,.failed("Wiley 需要登录，请点 ↗ 完成后刷新")).loginState.rawValue == "需重新登录")
    precondition(feed("IEEE",1,.failed("IEEE 作者页需要验证")).loginState.rawValue == "需人工验证")
    precondition(feed("IEEE",1,.failed("官网限流中")).loginState == .limited)
    let start = Date(timeIntervalSince1970:20000)
    var retry: SubmissionRetry?
    var now = start
    for (index,wait) in [60,180,600].enumerated() {
        let clock = SubmissionClock(now:now)
        retry = SubmissionRetry(index == 1 ? .failed("连接网站超时") : gateway, previous:retry, now:now)
        now = now.addingTimeInterval(TimeInterval(wait))
        precondition(retry?.number == index+1 && retry?.earliest == now)
        precondition(clock.background(at:now.addingTimeInterval(-1),pending:retry) == nil)
        precondition(clock.background(at:now,pending:retry) == .retry)
    }
    precondition(SubmissionRetry(gateway, previous:retry, now:now) == nil)
    let later = now.addingTimeInterval(7200)
    let delayed = SubmissionRetry(gateway, previous:nil, now:now, notBefore:later)
    precondition(SubmissionClock(now:now).background(at:later.addingTimeInterval(-1),pending:delayed) == nil)
    precondition(SubmissionClock(now:now).background(at:later,pending:delayed) == .hourly)
    for result:SubmissionRefreshStatus in [.succeeded(),.cancelled,.retryReady,.failed("HTTP 401"),.failed("HTTP 403"),
        .failed("HTTP 404"),.failed("HTTP 429"),.failed("无法建立安全连接"),.failed("IEEE 登录超时"),
        .failed("HTTP 502 · 要求安全验证"),.partial("网络未连接 · 请先登录"),.failed("写入本机投稿记录失败")] {
        precondition(SubmissionRetry(result, previous:retry, now:now) == nil)
        precondition(SubmissionRetry(result, previous:nil, now:now) == nil)
    }
    print("PASS transport labels, backoff, cap, expiry, Retry-After and no automatic authentication retries")
    precondition(feed("IEEE",1,.cancelled).loginState == .cancelled)
    precondition(feed("IEEE",1,.retryReady).loginState == .retry)
    zero.includeInUpdates = false
    precondition(PanelFeed.updates([zero]).isEmpty)
    print("PASS dashboard, full status list, authentication, verification, article tracking, zero papers and disconnected account")
    let rows = try! IEEEStore.springerRows("""
    [{"number":"1","title":"Example A","publication":"Journal A","status":"Peer review","submittedAt":12345678},
     {"number":"1","title":"Example B","publication":"Journal B","status":"Accepted","submittedAt":12345778},
     {"number":"pending:Demo","title":"Demo","publication":"Journal C","status":"Declined"}]
    """,previous:[])
    precondition(rows.first?.title=="Example B" && rows.last?.category == .rejected)
    let updated = try! IEEEStore.springerRows("""
    [{"number":"SN-3","title":"Demo","publication":"Journal C","status":"Declined"}]
    """,previous:rows)
    precondition(updated.first?.attemptID==rows.last?.attemptID)
    precondition((try? IEEEStore.springerRows("[]",previous:rows))==nil)
    let other=IEEEManuscript(number:"1",title:"Unrelated",status:"Under Review",publication:"Journal A",overview:nil)
    let combined=SubmissionIndex(venues:[],ieee:rows+[other],elsevier:[])
    precondition(combined.springerTotals.pending==1 && combined.springerTotals.accepted==1 && combined.ieeeTotals.total==1 && combined.totals.total==3)
    precondition(Portal.springer.storeID != Portal.ieee.storeID && Portal.springer.storeID != Portal.openReview.storeID)
    let legacy=try! JSONDecoder().decode(AccountVault.Accounts.self,from:Data("{}".utf8))
    precondition(legacy.empty && legacy.springer==nil)
    print("PASS Springer Nature isolated IDs, status, dates, assigned number, old vault and cache protection")
    do {
        let providers:[Portal]=[.openReview,.ieee,.springer,.taylor,.wiley]
        precondition(Set(providers.map(\.storeID)).count == providers.count)
        for path in ["new-api.taylorfrancis.com/user-auth/authorize?state=mock",
                     "api.taylorfrancis.com/v2/auth/user/auth/authorize",
                     "new-api.taylorfrancis.com/user-auth/callback/example"] {
            let broker=URL(string:"https://"+path)!
            precondition(Portal.taylor.permits(broker) && !Portal.taylor.passwordPage(broker) && !Portal.wiley.permits(broker))
        }
        precondition(!Portal.taylor.permits(URL(string:"https://new-api.taylorfrancis.com/unrelated")!))
        for portal in [Portal.taylor,.wiley] {
            let link=portal.authorDashboard!
            precondition(portal.permits(link) && !portal.passwordPage(link))
            for url in ["https://openreview.net/login","https://services10.ieee.org/idp/SSO.saml2",
                        "https://\(link.host!).example.invalid/dashboard","http://\(link.host!)/dashboard",
                        "https://\(link.host!):8080/dashboard","https://name@\(link.host!)/dashboard"] {
                precondition(!portal.permits(URL(string:url)!))
            }
        }
        let tay=try! IEEEStore.publisherRows("""
        [{"title":"T-A","publication":"One","number":"21","status":"With Editor"},
         {"title":"T-B","publication":"Two","number":"21","status":"Rejected"}]
        """,portal:.taylor,previous:[])
        let w=try! IEEEStore.publisherRows("""
        [{"title":"W-A","publication":"One","number":"21","status":"Article Accepted"},
         {"title":"W-B","publication":"Two","number":"pending:W-B","status":"Under Review"}]
        """,portal:.wiley,previous:[])
        let all=tay+w
        precondition(Set(all.map(\.attemptID)).count==4)
        let idx=SubmissionIndex(venues:[],ieee:all,elsevier:[])
        precondition(idx.totals.total==3 && idx.journalTotals("Wiley").accepted==1 && idx.journalTotals("Taylor & Francis").pending==1 && idx.ieeeTotals.total==0)
        let widgets=WidgetPapers(idx,venues:[],journals:all,trackers:[])
        precondition(widgets.all.count==3 && widgets.all.first(where:{$0.source=="Wiley"})?.sourceCount==2)
        let numbered=try! IEEEStore.publisherRows("""
        [{"title":"W-B","publication":"Two","number":"W-19","status":"Manuscript Withdrawn"}]
        """,portal:.wiley,previous:w)
        precondition(numbered.count==2 && numbered.first?.attemptID==w.last?.attemptID &&
                     numbered.first?.category == .withdrawn && numbered.last?.retained==true)
        let sparse=try! IEEEStore.publisherRows("""
        [{"title":"W-B","publication":"Two","number":"pending:W-B","status":"Under Review"}]
        """,portal:.wiley,previous:numbered)
        precondition(sparse.count==2 && sparse.first?.number=="W-19")
        precondition((try? IEEEStore.publisherRows("[]",portal:.wiley,previous:w))==nil)
        let before=tay.map { SubmissionChange(number:$0.number,status:$0.status,attemptID:$0.attemptID) }
        let after=[before[0],SubmissionChange(number:"21",status:"Accepted",attemptID:tay[1].attemptID)]
        precondition(SubmissionChange.differences(before,after).map(\.message)==["21 · Rejected → Accepted"])
        print("PASS Taylor & Francis / Wiley isolation, counts, widget, notifications, pending IDs and retention")
    }
    #endif
    func paper(_ id: String, _ title: String, _ status: PaperStatus, _ roles: [AuthorRole]) -> Paper {
        Paper(number: id, title: title, status: status, reviews: nil, averageRating: nil, authorRoles: roles, submittedAt: 1)
    }
    let papers = [paper("1","Example",.pending,[.first,.corresponding]),
                  paper("2","Early",.pending,[.first]), paper("3","Old",.rejected,[.first]),
                  paper("4","Removed",.withdrawn,[.second]), paper("5","Other",.accepted,[.last])]
    let venue = Venue(name: "Test", detail: "", console: "a", pending: 0, withdrawn: 0, rejected: 0, papers: papers)
    let journal = IEEEManuscript(number: "1",title: "Early",status: "Accepted",publication: "IEEE",overview: nil,
                                 authorRoles: [.second,.last],submittedAt: 86401)
    func make(_ role: AuthorRole?) -> SubmissionIndex {
        SubmissionIndex(venues: [venue], ieee: [journal], elsevier: [],role: role)
    }
    let defaults=UserDefaults.standard
    defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    defaults.setVolatileDomain(["authorNames":"Alice Wu；吴例", "authorIdentityChanged":true], forName:UserDefaults.argumentDomain)
    var sample=journal
    sample.reassign()
    precondition(sample.authorRoles == nil)
    sample.byline=AuthorByline(names:["Alice Wu","Bob Lee"],corresponding:["吴例"],complete:true)
    sample.reassign()
    precondition(sample.authorRoles == [.first,.corresponding])
    defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    defaults.setVolatileDomain(["authorNames":"Bob Lee"], forName:UserDefaults.argumentDomain)
    sample.reassign()
    precondition(sample.authorRoles == [.second,.last])
    defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    #if !LOCAL_WIDGET
    for list in ["","Bob Lee；Carol Wu",""] {
        defaults.setVolatileDomain(["authorNames":"Alice Wu","legacyCorrespondenceOwner":"Alice Wu","legacyCorrespondenceRule":list], forName:UserDefaults.argumentDomain)
        let result=AuthorRole.resolve(in:["Other","LEE Bob","Alice Wu"],confirmedCorresponding:false)
        precondition(result.inferred == !list.isEmpty)
        precondition(result.roles == (list.isEmpty ? [.last] : [.last,.corresponding]))
        precondition(!AuthorRole.resolve(in:["Other","Bob Lee","Nobody"],confirmedCorresponding:nil).inferred)
        precondition(!AuthorRole.resolve(in:["Bob Lee","Other","Alice Wu"],confirmedCorresponding:nil).inferred)
        let official=AuthorRole.resolve(in:["Alice Wu","Bob Lee"],confirmedCorresponding:true)
        precondition(!official.inferred && official.roles == [.first,.corresponding])
        defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    }
    defaults.setVolatileDomain(["authorNames":"Somebody Else","legacyCorrespondenceOwner":"Alice Wu","legacyCorrespondenceRule":"Bob Lee",
        Correspondence.key:[journal.attemptID:true,venue.attemptID(papers[0]):false,venue.attemptID(papers[2]):true]], forName:UserDefaults.argumentDomain)
    precondition(AuthorRole.secondAuthors.isEmpty)
    let custom=make(.corresponding)
    precondition(custom.totals.total==1 && custom.visible(journal.attemptID))
    precondition(make(.first).totals.total==1 && make(.second).totals.total==1)
    precondition(custom.checklist.count==6 && custom.checklist.filter{$0.active}.count==3)
    defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    defaults.setVolatileDomain([Correspondence.key:[String:Bool]()],forName:UserDefaults.argumentDomain)
    precondition(Correspondence.edits.isEmpty)
    #endif
    let original = make(nil)
    precondition(original.totals.total == 3 && original.visible(venue.attemptID(papers[2])))
    for role in [AuthorRole.first,.second,.corresponding,.last] {
        let selection = make(role)
        precondition(selection.totals.total == original.roles.filter { $0.contains(role) }.count)
        precondition(selection.roles == original.roles)
        precondition(!selection.visible(venue.attemptID(papers[1])))
        precondition(!selection.visible(venue.attemptID(papers[2])))
        precondition(!selection.visible(venue.attemptID(papers[3])))
        precondition(selection.visible(venue.attemptID(papers[0])) == (role == .first || role == .corresponding))
        precondition(selection.visible(journal.attemptID) == (role == .second || role == .last))
    }
    precondition(make(.last).totals.accepted == 2 && make(.corresponding).totals.total == 1)
    print("PASS author roles, overlapping authorship, closed and superseded submissions")
}

#if !LOCAL_WIDGET
private func verifySubmissionNotices() {
    func conference(_ number:String, reviews:Int?, score:String?=nil, status:PaperStatus = .pending) -> SubmissionChange {
        let paper=Paper(number:number,title:"Private title",status:status,reviews:reviews,averageRating:score)
        return Venue(name:"Conference",detail:"",console:"demo/Authors",pending:1,withdrawn:0,rejected:0,papers:[paper]).alertRows[0]
    }
    let old=conference("1",reviews:0)
    let added=conference("2",reviews:1)
    let archived=conference("3",reviews:0,status:.withdrawn)
    let rejected=conference("4",reviews:0,status:.rejected)
    let addedRows=SubmissionChange.differences([old],[old,archived,added,rejected,added])
    precondition(addedRows.map(\.message)==["新增投稿 · 2 · 待定"])
    precondition(SubmissionChange.differences([], [old,added],hasBaseline:false).isEmpty)
    precondition(SubmissionChange.differences([], [added],hasBaseline:true).count==1) // first paper in a new venue
    precondition(SubmissionChange.differences([old], [conference("1",reviews:nil)]).isEmpty)
    let reviewed=conference("1",reviews:2,score:"4/5",status:.accepted)
    let updates=SubmissionChange.differences([old],[reviewed])
    precondition(updates.map(\.message)==["1 · 已提交评审 0 → 2 份 · 待定 → 录用 · 评审分数已更新"])
    let fewer=SubmissionChange.differences([reviewed],[conference("1",reviews:1,score:"4/5",status:.accepted)])
    precondition(fewer.map(\.message)==["1 · 已提交评审 2 → 1 份"])
    precondition(SubmissionNotice.content("OpenReview",changes:[])==nil)
    let banner=SubmissionNotice.content("OpenReview",changes:updates)!
    precondition(banner.body==updates.first?.message && banner.title.contains("OpenReview") && banner.sound != nil)
    let batch=SubmissionNotice.content("Conference",changes:updates+addedRows+addedRows)!
    precondition(batch.title.contains("3 篇") && batch.body.contains("新增投稿 2 篇") &&
                 batch.body.contains("审稿进度变化 1 篇") && batch.body.contains("状态或评分变化 1 篇"))
    print("PASS new venue, first import, new and archived papers, OpenReview review counts, combined and grouped notifications")

    func tracker(_ number:String, _ invited:String?, _ accepted:String?, _ completed:String?) -> SubmissionChange {
        ElsevierPaper(title:"Private title",status:"Under Review",number:number,publication:"Example",
            firstAuthor:nil,correspondingAuthor:nil,submittedOn:nil,reviewsCompleted:completed,
            reviewsAccepted:accepted,reviewsInvited:invited,lastReviewActivity:nil).alertRow
    }
    let first=tracker("J-1","2","0","0")
    let next=tracker("J-1","2 +","2","1")
    let messages=SubmissionChange.differences([first],[next,next])
    precondition(messages.map(\.message)==["J-1 · 邀请审稿 2 → 2+ · 接受审稿 0 → 2 · 完成审稿 0 → 1"])
    precondition(SubmissionChange.differences([next],[tracker("J-1","2+","02","1")]).isEmpty)
    let absent=tracker("J-1",nil,"—","Last review activity")
    precondition(SubmissionChange.differences([first],[absent]).isEmpty)
    precondition(SubmissionChange.differences([absent],[next]).isEmpty)
    precondition(SubmissionChange.differences([next],[tracker("J-1R1","0","0","0")]).isEmpty)
    precondition(SubmissionChange.differences([next],[next,tracker("J-2",nil,nil,nil)]).first?.added==true)
    for source in ["IEEE","Springer Nature","Taylor & Francis","Wiley"] {
        let journal=IEEEManuscript(number:"pending:Private title",title:"Private title",status:"Submitted",
                                   publication:"Test",overview:nil,springer:source=="Springer Nature",
                                   publisher:["Taylor & Francis","Wiley"].contains(source) ? source:nil)
        let newPaper=SubmissionChange.differences([first],[journal.alertRow])
        precondition(newPaper.map(\.message)==["新增投稿 · 待分配稿号 · Submitted"])
        var assigned=journal
        assigned.originalNumber=journal.number
        assigned.number="X-22"
        precondition(SubmissionChange.differences([journal.alertRow],[assigned.alertRow]).isEmpty)
        assigned.retained=true
        precondition(SubmissionChange.differences([first],[assigned.alertRow]).isEmpty)
    }
    print("PASS reviewer invitation, acceptance, completion, thresholds, missing fields, revisions, provisional IDs and title privacy")
}
#endif
