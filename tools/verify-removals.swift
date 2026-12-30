import Foundation

@MainActor
func verifySubmissionRemoval(_ dir: URL) throws {
    let name = "paperdeck-removals-" + UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let blocks = SubmissionBlocks(prefs)
    prefs.set(false,forKey:SubmissionAlerts.key) // Never post a live notification from tests.
    let history=SubmissionAlertHistory(prefs)
    func check(_ value: Bool, _ reason: String) throws {
        if !value { throw SubmissionReadError(reason) }
    }

    let one = Paper(number: "7", title: "Repeated study", status: .pending, reviews: 2, averageRating: "4/5", authorRoles:[.first])
    let old = Paper(number: "9", title: "Older attempt", status: .rejected, reviews: nil, averageRating: nil)
    let a = Venue(name:"Venue A", detail:"", console:"A/Authors", pending:1, withdrawn:0, rejected:1, papers:[one,old])
    let b = Venue(name:"Venue B", detail:"", console:"B/Authors", pending:1, withdrawn:0, rejected:0, papers:[one])
    let snapshot = Snapshot(date:"example date", venues:[a,b])
    do {
        let suite=name+"-batch"
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(false,forKey:SubmissionAlerts.key)
        let withdrawn=Paper(number:"11",title:"Withdrawn",status:.withdrawn,reviews:nil,averageRating:nil)
        let desk=Paper(number:"12",title:"Desk",status:.deskRejected,reviews:nil,averageRating:nil)
        let accepted=Paper(number:"13",title:"Accepted",status:.accepted,reviews:nil,averageRating:nil)
        var venue=a
        venue.papers=[one,old,withdrawn,desk,accepted]
        let seed=Snapshot(date:snapshot.date,venues:[venue,b])
        let index=SubmissionIndex(venues:seed.venues,ieee:[],elsevier:[])
        let preview=index.historyItems
        let ids=try SubmissionCleanup.verify(preview,current:preview)
        try check(ids==Set([a.attemptID(old),a.attemptID(withdrawn),a.attemptID(desk),b.attemptID(one)]) && preview.filter(\.closed).count==3,"all crossed out rows, including transfer")
        try check(index.totals.total==2,"active count before cleanup")
        let group=index.decisions[b.attemptID(one)]!.group
        let separate=SubmissionIndex(venues:seed.venues,ieee:[],elsevier:[],choices:[group:SubmissionIndex.separate])
        try check(separate.historyItems.count==3 && separate.totals.total==3,"independently counted titles protected")
        try check((try? SubmissionCleanup.verify(preview,current:separate.historyItems))==nil,"stale selection")
        try check((try? SubmissionCleanup.verify([],current:preview))==nil,"empty selection")
        let c=Venue(name:"Venue C",detail:"",console:"C/Authors",pending:1,withdrawn:0,rejected:0,papers:[one])
        let trio = SubmissionIndex(venues:[venue,b,c],ieee:[],elsevier:[])
        let originalGroup = trio.decisions[c.attemptID(one)]!.group
        let pinned = SubmissionIndex(venues:[venue,b,c],ieee:[],elsevier:[],choices:[originalGroup:c.attemptID(one)])
        let remaining = pinned.survivingChoices(afterRemoving:[b.attemptID(one)])
        let pair = SubmissionIndex(venues:[venue,c],ieee:[],elsevier:[],choices:remaining)
        try check(!pair.excluded(c.attemptID(one)) && pair.excluded(a.attemptID(one)),"partial cleanup preserves manual winner")
        let chosen=try SubmissionCleanup.verify(preview.filter(\.closed),current:preview)
        let temp=PaperStore(seed:seed,cache:dir.appendingPathComponent("batch-temp.json"),defaults:defaults)
        try check(try temp.removeSubmissions(chosen,mode:.temporary)==chosen,"temporary subset")
        try check(temp.snapshot.venues[1].papers?.count==1 && temp.filteredVenue(venue).papers?.count==5,"restore next refresh")
        let cache=dir.appendingPathComponent("batch-permanent.json")
        let permanent=PaperStore(seed:seed,cache:cache,defaults:defaults)
        try check(try permanent.removeSubmissions(ids,mode:.permanent)==ids,"batch suppression")
        let reload=PaperStore(seed:seed,cache:cache,defaults:defaults)
        let venues=reload.snapshot.venues
        let after=SubmissionIndex(venues:venues,ieee:[],elsevier:[])
        try check(after.historyItems.isEmpty && after.totals.total==2 && after.totals.accepted==1,"active and accepted preserved")
        try check(WidgetPapers(after,venues:venues,journals:[],trackers:[]).preview().listCount==2,"batch widget count")
        try check(reload.filteredVenue(venue).papers?.map(\.number)==["7","13"] && reload.filteredVenue(b).papers?.isEmpty==true,"permanent filtering after restart")
        print("PASS batch cleanup scope, manual choices, stale confirmation, temporary subset, restart and widget")
    }
    let merged=AccountDeck.merged([snapshot,snapshot])
    try check(merged.venues.count==2 && merged.venues[0].papers?.count==2 && merged.venues[1].count==1,"profile merge venue identity")
    let legacy=try JSONDecoder().decode(AccountVault.Accounts.self,from:Data(#"{"review":{"account":"old","password":"fixture"}}"#.utf8))
    try check(legacy.review?.account=="old" && legacy.extras==nil,"legacy profile migration")
    var accounts=legacy
    accounts.extras=[]
    for portal in [Portal.openReview,.ieee,.springer] {
        let id=UUID()
        let secondary=PortalLogin(portal,defaults:prefs,accountID:id)
        let primary=PortalLogin(portal,defaults:prefs)
        primary.enable();secondary.enable();secondary.pause()
        try check(secondary.paused && !primary.paused,"independent login pause")
        try check(PortalLogin(portal,defaults:prefs,accountID:id).enabled,"restart account configuration")
        secondary.disable()
        try check(primary.enabled && !secondary.enabled,"per-account refresh")
        let profile=AccountVault.Profile(id:id,portal:portal,name:"user",alias:"team",enabled:false)
        accounts.extras?.append(.init(profile:profile,secret:.init(account:"user",password:"fixture-secret")))
    }
    let notices=SubmissionChange.differences([],[a.alertRows[0],b.alertRows[0]],hasBaseline:true)
    let round=SubmissionAlertHistory.Round()
    try check(round.unique(notices).count==2 && round.unique(notices).isEmpty,"one notification per attempt per round")
    try check(SubmissionAlertHistory.Round().unique(notices).count==2,"new round notification")
    print("PASS shared manuscript notifications, distinct venues and next refresh")
    let vaultURL=dir.appendingPathComponent("profile-check")
    _=try AccountVault.create("fixture-pass",at:vaultURL).saving(accounts)
    let (_,decoded)=try AccountVault.unlock("fixture-pass",at:vaultURL)
    try check(decoded==accounts,"encrypted profile restoration")
    let names=AccountVault.Names.read(at:vaultURL)
    let indexData=try Data(contentsOf:vaultURL.appendingPathExtension("names"))
    try check(names?.extras?.count==3 && indexData.range(of:Data("fixture-secret".utf8))==nil,"metadata contains no secrets")
    print("PASS legacy migration, encrypted profiles, independent pause and startup refresh, conference merge")
    let temporary = PaperStore(seed:snapshot,cache:dir.appendingPathComponent("temporary.json"),defaults:prefs)
    try check(try temporary.removeSubmission(a.attemptID(one),mode:.temporary),"temporary conference deletion")
    let returning=history.changes(before:[],after:a.alertRows,hasBaseline:true)
    try check(returning.isEmpty,"temporary conference restore")
    try check(try temporary.removeSubmission(b.attemptID(one),mode:.temporary),"second conference deletion")
    let distinct=history.changes(before:[],after:[a.alertRows[0],b.alertRows[0]],hasBaseline:true)
    try check(distinct.count==1 && distinct[0].added,"venue collision")
    let url = dir.appendingPathComponent("conferences.json")
    let review = PaperStore(seed:snapshot, cache:url, defaults:prefs)
    try check(try review.removeSubmission(a.attemptID(old), mode:.temporary), "temporary failed")
    try check(review.snapshot.venues[0].statistics.rejected == 0 && review.snapshot.date == snapshot.date, "history or date")
    try check(review.filteredVenue(a).papers?.count == 2, "temporary restore")
    try check(try review.removeSubmission(a.attemptID(one), mode:.permanent), "permanent failed")
    try check(review.snapshot.venues[0].count == 0, "last row")
    try check(review.filteredVenue(a).papers?.map(\.number) == ["9"] && review.filteredVenue(b).count == 1, "conference isolation")
    let restored = PaperStore(seed:snapshot, cache:url, defaults:prefs)
    try check(restored.snapshot.venues[0].count == 0 && restored.filteredVenue(a).pending == 0, "restart")
    let changed = SubmissionIndex(venues:restored.snapshot.venues, ieee:[], elsevier:[])
    try check(changed.totals.total == 1 && changed.roles.count == 1 && changed.checklist.count == 1, "counts and author choices")
    let widget = WidgetPapers(changed, venues:restored.snapshot.venues, journals:[], trackers:[])
    try check(widget.items.map(\.id) == [b.attemptID(one)] && widget.preview().listCount == 1, "widget filtered")
    let list = WidgetPaperList()
    list.selection = WidgetSelection([a.attemptID(one), b.attemptID(one)])
    list.beginChoosing()
    list.forget(a.attemptID(one), defaults:prefs)
    try check(list.selection == list.draft && WidgetSelection.load(from:prefs).ids == [b.attemptID(one)], "widget slots")
    let data = try PortableExport.data(venues:restored.snapshot.venues, journals:[], trackers:[])
    let json = try JSONSerialization.jsonObject(with:data) as! [String:Any]
    try check((json["papers"] as? [[String:Any]])?.count == 1, "backup")
    print("PASS conferences, same title & number, history, restart, counts, widget, author filter and export")

    let first = IEEEManuscript(number:"J-7", title:"Review", status:"Under Review", publication:"Test", overview:nil)
    let second = IEEEManuscript(number:"J-8", title:"Review", status:"Rejected", publication:"Test", overview:nil)
    let date = Date(timeIntervalSince1970:1234)
    let journalURL = dir.appendingPathComponent("journal.json")
    let original = IEEESnapshot(date:date, manuscripts:[first,second])
    let updated=IEEEManuscript(number:"J-7",title:"Review",status:"Accepted",publication:"Test",overview:nil)
    let joined=AccountDeck.merged([original,IEEESnapshot(date:date.addingTimeInterval(45),manuscripts:[updated])])
    try check(joined?.manuscripts.count==2 && joined?.manuscripts.first(where:{$0.number=="J-7"})?.status=="Accepted","journal dedup and latest result")
    print("PASS journal merge by manuscript ID and latest refresh")
    try JSONEncoder().encode(original).write(to:journalURL)
    let journal = IEEEStore(cache:journalURL, defaults:prefs)
    let live = IEEEManuscript(number:"J-9",title:"Unannounced title",status:"Under Review",publication:"Test",overview:nil)
    let all = [first.alertRow,live.alertRow]
    try check(history.changes(before:all,after:[first.alertRow],hasBaseline:true).isEmpty,"omission announcement")
    let reloaded=SubmissionAlertHistory(prefs)
    try check(reloaded.changes(before:[first.alertRow],after:all,hasBaseline:true).isEmpty,"return after missing row")
    try check(reloaded.changes(before:all,after:all,hasBaseline:true).isEmpty,"repeat announcement")
    try check(try journal.removeSubmission(first.attemptID, mode:.temporary), "delete live journal")
    try check(reloaded.changes(before:[second.alertRow],after:[first.alertRow,second.alertRow,live.alertRow],hasBaseline:true)
        .map(\.message)==["新增投稿 · J-9 · Under Review"],"temporary journal return with a new paper")
    try JSONEncoder().encode(original).write(to:journalURL)
    let refreshed=IEEEStore(cache:journalURL, defaults:prefs)
    try check(try refreshed.removeSubmission(second.attemptID, mode:.temporary), "delete rejected")
    let known = refreshed.snapshot!.manuscripts
    try check(known.count == 1 && refreshed.snapshot?.date == date, "delete doesn't refresh")
    let full = try IEEEStore.mergedPublishingRows([first,second], previous:known)
    try check(blocks.keeping(full).count == 2, "temporary journal restore")
    try check(try refreshed.removeSubmission(first.attemptID, mode:.permanent), "delete journal")
    try check(try !refreshed.removeSubmission(first.attemptID, mode:.temporary), "stale menu")
    var lower = first
    lower.number = "j-7"
    try check(blocks.keeping([lower,second]).map(\.number) == ["J-8"], "IEEE same-title and case")
    try check(IEEEStore(cache:journalURL,defaults:prefs).snapshot?.manuscripts.isEmpty == true, "journal reload")
    let s1 = #"[{"number":"MS-001.R1","publication":"Heart","scholarSite":"heart","status":"Under Review","title":"Study","revision":"R1","reviewsCompleted":"0","reviewsAccepted":"2","statusUpdatedOn":"2026-03-20"}]"#
    let v1=try IEEEStore.publisherRows(s1,portal:.scholarOne,previous:[])
    let nextS1=s1.replacingOccurrences(of:"R1",with:"R2")
    let v2=try IEEEStore.publisherRows(nextS1,portal:.scholarOne,previous:v1)
    let secondSite=try IEEEStore.publisherRows(s1.replacingOccurrences(of:"heart",with:"gut"),portal:.scholarOne,previous:v2)
    let both=try IEEEStore.publisherRows(s1,portal:.scholarOne,previous:secondSite)
    try check(v1.count==1 && v2.count==1 && v1[0].attemptID==v2[0].attemptID && v1[0].removalID==v2[0].removalID,"S1 revision identity")
    try check(both.count==2 && both.first(where:{$0.scholarSite=="heart"})?.revision=="R2","S1 sites & version")
    try check(v2[0].scholarProgress?.completed=="0" && v2[0].scholarProgress?.invited==nil && v2[0].scholarProgress?.updated=="2026-03-20","S1 counters")
    let urlS1="https://mc.manuscriptcentral.com/heart"
    try check(IEEEStore.journalCode(urlS1)=="heart" && IEEEStore.journalCode(urlS1+"?token=1")==nil && IEEEStore.journalCode("https://mc.manuscriptcentral.com.evil.org/heart")==nil,"S1 entry")
    try check(!Portal.scholarOne.passwordPage(URL(string:urlS1)!) && !Portal.scholarOne.permits(URL(string:"https://example.org/heart")!),"S1 no passwords")
    var s1Updated=v2[0]; s1Updated.reviewsCompleted="1"
    try check(SubmissionChange.differences([v2[0].alertRow],[s1Updated.alertRow]).first?.reviewCountChanged==true,"S1 review notification")
    let s1Portable=try PortableExport.data(venues:[],journals:v2,trackers:[])
    let s1Backup=String(decoding:s1Portable,as:UTF8.self)
    try check(s1Backup.contains("ScholarOne|heart|ms-001") && s1Backup.contains("reviewsCompleted") && s1Backup.contains("R2"),"S1 portable identity")
    let s1Index=SubmissionIndex(venues:[],ieee:v2,elsevier:[],choices:[:])
    let s1Rows=WidgetPapers(s1Index,venues:[],journals:v2,trackers:[]).all
    try check(s1Rows.first?.elsevier?.completed=="0" && s1Rows.first?.reviewVersion=="修订版 R2","S1 widget")
    print("PASS ScholarOne journal scoping, revisions, notification, backup, widget and URL checks")
    let s1url=journalURL.appendingPathExtension("s1")
    try JSONEncoder().encode(IEEESnapshot(date:Date(),manuscripts:both)).write(to:s1url)
    let s1store=IEEEStore(portal:.scholarOne,cache:s1url,defaults:prefs)
    try check(try s1store.removeSubmission(v1[0].attemptID,mode:.permanent),"S1 delete")
    try check(blocks.keeping(both).count==1 && blocks.keeping(v1).isEmpty,"S1 delete only this journal")
    let bmjPage = #" [{"number":"bmj-2025-123456","title":"bmj-2025-123456","publication":"BMJ","status":"With Editor","bmjDirect":true,"submittedAt":1781222400}]"#
    let bmjList = #"[{"number":"bmj-2025-123456","title":"Example study","publication":"The BMJ","status":"Accepted"}]"#
    let direct=try IEEEStore.publisherRows(bmjPage,portal:.bmj,previous:[])
    let named=try IEEEStore.publisherRows(bmjList,portal:.bmj,previous:direct)
    let back=try IEEEStore.publisherRows(bmjPage,portal:.bmj,previous:named)
    try check(back.count==1 && back[0].title=="Example study" && back[0].publication=="The BMJ" &&
              named[0].submittedAt==direct[0].submittedAt && back[0].attemptID==direct[0].attemptID,"BMJ identity and metadata")
    var other=named[0]
    other.number="bmj-2025-654321"
    let lookup=try IEEEStore.publisherRows(bmjPage,portal:.bmj,previous:named+[other])
    try check(back[0].bmjDirect != true && lookup.count==2 && lookup.allSatisfy{$0.bmjDirect != true && $0.retained != true},
              "BMJ article lookup keeps ORCID history connected and other rows current")
    let handoff=try PortableExport.data(venues:[],journals:named,trackers:[])
    let encoded=String(decoding:handoff,as:UTF8.self)
    try check(encoded.contains("BMJ|bmj-2025-123456") && !encoded.contains("bmjDirect"),"BMJ backup identity")
    try check(history.changes(before:direct.map(\.alertRow),after:named.map(\.alertRow),hasBaseline:true).count==1,"BMJ decision alert")
    let bmjFile=dir.appendingPathComponent("bmj.json")
    try JSONEncoder().encode(IEEESnapshot(date:date,manuscripts:lookup)).write(to:bmjFile)
    let bmjStore=IEEEStore(portal:.bmj,cache:bmjFile,defaults:prefs)
    let bmjReloaded=bmjStore.snapshot?.manuscripts ?? []
    try check(bmjReloaded.count==2 && bmjReloaded.allSatisfy{$0.bmjDirect != true},"BMJ reload preserves ORCID mode")
    try check(try bmjStore.removeSubmission(named[0].attemptID,mode:.permanent),"BMJ delete")
    try check(blocks.keeping(direct).isEmpty,"BMJ hidden title cannot undo permanent removal")
    print("PASS BMJ guest ID, ORCID merge, protected title, alert, backup, permanent removal")
    for portal in [Portal.springer, .taylor, .wiley, .frontiers] {
        var paper = first
        paper.springer = portal == .springer ? true : nil
        paper.publisher = portal.usesAuthorDashboard ? portal.rawValue : nil
        try check(blocks.keeping([paper]).count == 1, "platform collision")
        let file = dir.appendingPathComponent(portal.key + ".json")
        try JSONEncoder().encode(IEEESnapshot(date:date, manuscripts:[paper])).write(to:file)
        let store = IEEEStore(portal:portal,cache:file,defaults:prefs)
        try check(try store.removeSubmission(paper.attemptID, mode:.permanent), "publisher delete")
        try check(blocks.keeping([paper]).isEmpty, "publisher reappeared")
        paper.publication = "Other journal"
        try check(blocks.keeping([paper]).count == 1, "journal must scope identical numbers")
    }
    var assigning = IEEEManuscript(number:"pending:New paper",title:"New paper",status:"Submitted",publication:"Test",overview:nil,publisher:"Wiley")
    blocks.block(assigning.removalID)
    var earlier = assigning
    earlier.number = "W-10"
    try check(blocks.keeping([earlier]).count == 1 && blocks.keeping([earlier], replacing:[earlier]).count == 1,
              "pending alias matched existing submission")
    assigning.number = "W-12"
    let assigned = blocks.keeping([earlier,assigning], replacing:[earlier])
    try check(assigned.map(\.number) == ["W-10"] && blocks.keeping([assigning]).isEmpty, "number assigned")
    assigning.number = "W-13"
    try check(blocks.keeping([assigning]).count == 1, "new submission of same title")
    print("PASS IEEE, Springer Nature, Taylor & Francis, Wiley, pending IDs and cross-platform isolation")

    let trackerURL = dir.appendingPathComponent("tracker.json")
    let tracker = ElsevierStore(cache:trackerURL,defaults:prefs)
    let cn = ElsevierLinks.chinaURL("demo")!
    let editorialManagerFixtureURL = ElsevierLinks.journalURL("fixture")!
    func paper(_ number: String) -> ElsevierPaper {
        ElsevierPaper(title:"Sample",status:"With Editor",number:number,publication:"Demo Journal",
            firstAuthor:nil,correspondingAuthor:nil,submittedOn:nil,reviewsCompleted:nil,
            reviewsAccepted:nil,reviewsInvited:nil,lastReviewActivity:nil)
    }
    let manual = paper("P-4R1")
    let journalPaper = paper("F-1")
    try tracker.importPapers([manual],from:cn)
    try tracker.importPapers([journalPaper],from:editorialManagerFixtureURL)
    try check(try tracker.removeSubmission(manual.attemptID, mode:.temporary), "manual remove")
    try check(try tracker.removeSubmission(journalPaper.attemptID, mode:.temporary), "journal remove")
    try check(tracker.entries.isEmpty, "temporary removal")
    let again = ElsevierStore(cache:trackerURL,defaults:prefs)
    try check(again.entries.isEmpty, "deleted records stay hidden after restart")
    let newEntry=paper("P-15")
    let returned=SubmissionAlertHistory(prefs).changes(before:[],after:[manual.alertRow,journalPaper.alertRow,newEntry.alertRow],hasBaseline:true)
    try check(returned.map(\.message)==["新增投稿 · P-15 · With Editor"],"Elsevier restore and additional manuscript")
    print("PASS silent omission, temporary deletion, restart and genuine additions on the same refresh")
    try again.importPapers([manual],from:cn)
    try again.importPapers([journalPaper],from:editorialManagerFixtureURL)
    try check(again.papers.count == 2, "manual reimport")
    try check(try again.removeSubmission(journalPaper.attemptID, mode:.permanent), "permanent journal removal")
    try check(again.papers.count == 1, "journal paper still present")
    try check(try again.removeSubmission(manual.attemptID, mode:.permanent), "permanent manual removal")
    do {
        try again.importPapers([paper("P-4R2")],from:cn)
        throw SubmissionReadError("blocked revision imported")
    } catch let problem as SubmissionReadError where problem.message.contains("永久删除") {}
    try again.importPapers([manual,paper("P-6")],from:cn)
    try check(again.papers.map(\.number) == ["P-6"], "mixed batch")
    let saved = try String(contentsOf:trackerURL,encoding:.utf8)
    try check(!saved.contains("P-4") && !saved.contains(editorialManagerFixtureURL.absoluteString), "cache not cleared")
    try check(prefs.stringArray(forKey:SubmissionBlocks.key)?.allSatisfy { Data(base64Encoded:$0)?.count == 32 } == true, "raw identifiers")
    try verifyDashboardDeletion(dir,prefs)
    print("PASS Elsevier manual re-add, journal import, permanent delete, revisions, batches and data minimization")
}

// Exercise the desktop, overview and WidgetKit projections from the same live stores.
// A removed history row changes the local record count, never the active paper count.
@MainActor
private func verifyDashboardDeletion(_ dir: URL, _ prefs: UserDefaults) throws {
    func require(_ test: Bool, _ message: String) throws {
        if !test { throw SubmissionReadError("Dashboard deletion: " + message) }
    }
    let conferenceRows = (1...17).map { i in
        Paper(number: String(i), title: "Conference study \(i)", status: .pending, reviews: nil,
              averageRating: nil, authorRoles: [.first])
    }
    let venue = Venue(name:"Conference", detail:"", console:"Test/2027", pending:17, withdrawn:0, rejected:0, papers:conferenceRows)
    let conference = PaperStore(seed: Snapshot(date:"test", venues:[venue]), cache:dir.appendingPathComponent("counts-review.json"), defaults:prefs)
    let papers = (1...27).map { i in
        IEEEManuscript(number:"Count-\(i)", title:"Journal example \(i)",
                       status:i<=23 ? "Under Review":"Rejected", publication:"Test", overview:nil)
    }
    let file=dir.appendingPathComponent("counts-ieee.json")
    let stamp=Date(timeIntervalSince1970:12345)
    try JSONEncoder().encode(IEEESnapshot(date:stamp, manuscripts:papers)).write(to:file)
    let journal=IEEEStore(cache:file, defaults:prefs)
    func checkState(_ reviews:Int, _ journals:Int, _ history:Int) throws {
        let venues = conference.displaySnapshot.venues
        let rows = journal.displaySnapshot!.manuscripts
        let index = SubmissionIndex(venues:venues, ieee:rows, elsevier:[])
        let total = reviews + journals
        try require(index.totals.total == total && index.totals.pending == total, "total")
        try require(index.conferenceTotals.total == reviews && index.ieeeTotals.total == journals, "source count")
        try require(index.statistics(venues[0]).total == reviews, "venue count")
        let feed=PanelFeed(id:"ieee",name:"IEEE",total:index.ieeeTotals.total,records:rows.count,timestamp:"test",
                           status:IEEEStore.refreshOutcome(rows,automatic:false))
        try require(feed.historyCount == history, "history count")
        if case .succeeded(let text)=feed.footerStatus {
            try require(text=="已复用登录 · 本机 \(journals+history) 条", "refresh footer")
        } else {throw SubmissionReadError("Expected successful refresh")}
        let filtered = SubmissionIndex(venues:venues, ieee:rows, elsevier:[],role:.first)
        try require(filtered.totals.total == reviews, "author filter")
        let details=WidgetPapers(index,venues:venues,journals:rows,trackers:[])
        try require(details.items.count == total && details.preview().listCount == total,"widget count")
        let widget=WidgetSnapshot(pending:index.totals.pending,accepted:index.totals.accepted,
                                 conferences:reviews,journals:journals,lastUpdate:stamp,needsAttention:false,preview:details.preview())
        let path=dir.appendingPathComponent("counts-widget.json")
        _ = try WidgetSnapshot.publish(widget,at:path)
        try require(WidgetSnapshot.load(from:path)?.detailCount == total, "published snapshot")
        try require(journal.snapshot?.date == stamp, "refresh time unchanged")
    }
    try checkState(17,23,4)
    try require(try journal.removeSubmission(papers[0].attemptID,mode:.temporary),"active journal")
    try checkState(17,22,4)
    try require(try journal.removeSubmission(papers[24].attemptID,mode:.permanent),"closed journal")
    try checkState(17,22,3)
    try require(try conference.removeSubmission(venue.attemptID(conferenceRows[0]),mode:.permanent),"active conference")
    try checkState(16,22,3)
    try require(PanelFeed.summary(active:22,records:25,filtered:false)=="22 篇 · 历史 3 篇","journal label")
    try require(PanelFeed.summary(active:2,records:25,filtered:true)=="2 篇","filter would inflate history")
    try require(PanelFeed.summary(active:0,records:1,filtered:false)=="历史 1 篇","history-only venue")
    let restored=IEEEStore(cache:file,defaults:prefs)
    try require(restored.snapshot?.manuscripts.count == 25,"restart after two deletions")
    let batch=SubmissionIndex(venues:conference.snapshot.venues,ieee:restored.snapshot!.manuscripts,elsevier:[]).historyItems
    let ids=Set(batch.map(\.id))
    try require(ids.count==3,"three remaining historical journal rows")
    try require(try journal.removeSubmissions(ids,mode:.permanent)==ids,"batch journal cleanup")
    try checkState(16,22,0)
    let kept=IEEEStore(cache:file,defaults:prefs).snapshot?.manuscripts
    try require(kept?.map(\.number)==papers[1..<23].map(\.number),"only the 22 remaining active papers on disk")
    // The first live journal entry was removed temporarily above. A complete
    // portal refresh must restore it and skip all four permanent deletions.
    let returned=SubmissionBlocks(prefs).keeping(papers)
    try require(returned.map(\.number)==papers.prefix(23).map(\.number),"full journal refresh restores only temporary rows")
    print("PASS removal projections: 40 -> 39 -> 39 -> 38 -> 38, IEEE records 27 -> 26 -> 25 -> 22, history cleared, author and widget counts")
}
