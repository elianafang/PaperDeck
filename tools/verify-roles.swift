import Foundation
// Run with the same model structs as the app. Never contacts a portal.
func verifyRoles() {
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
