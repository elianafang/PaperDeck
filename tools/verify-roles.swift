import Foundation
// Run with the same model structs as the app. Never contacts a portal.
func verifyRoles() {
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
    print("PASS dashboard empty, history, pending links, two-row status priority and overflow")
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
