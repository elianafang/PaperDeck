import AppKit
import UniformTypeIdentifiers

// Deliberately separate from Codable snapshots, which may include private links.
enum PortableExport {
    static func data(venues:[Venue], journals:[IEEEManuscript], trackers:[ElsevierPaper]) throws -> Data {
        let prefs=UserDefaults.standard
        let choices=prefs.dictionary(forKey:SubmissionIndex.choiceKey) as? [String:String] ?? [:]
        let index=SubmissionIndex(venues:venues,ieee:journals,elsevier:trackers,choices:choices)
        let edits=Correspondence.edits
        let fmt=ISO8601DateFormatter()
        fmt.formatOptions=[.withFullDate,.withDashSeparatorInDate]
        var papers=[[String:Any]]()
        var manualGroups=[String:[Int]]()
        func append(_ id:String,_ source:String,_ venue:String,_ number:String,_ title:String,
                    _ state:PaperStatus,_ byline:AuthorByline?,_ roles:[AuthorRole]?,_ date:Double?,
                    key:String?=nil, detail:String="",rating:String="",assessment:String="",progress:WidgetSnapshot.ElsevierProgress?=nil){
            var row:[String:Any]=["id":[source,key ?? venue,number.isEmpty ? title:number].joined(separator:"|"),
                "source":source,"venue":venue,"number":number.hasPrefix("pending:") ? "待分配稿号":number,
                "title":title,"status":state == .deskRejected ? "rejected":state.rawValue,
                "detail":detail,"authors":byline?.names ?? [],"corresponding":byline?.corresponding ?? [],
                "partial":byline?.complete != true,"rating":rating,"assessment":assessment,
                "score":assessment.isEmpty ? rating:"OA "+assessment,
                "date":date.map {fmt.string(from:Date(timeIntervalSince1970:$0))} ?? ""]
            if source=="BMJ" {row["id"]="BMJ|"+number.lowercased()}
            if let progress {
                row["statusUpdatedOn"]=progress.updated
                row["reviewsCompleted"]=progress.completed
                row["reviewsAccepted"]=progress.accepted
                row["reviewsInvited"]=progress.invited
            }
            if let marked=edits[id]{row["correspondenceOverride"]=marked}
            if byline?.names?.isEmpty != false {row["role"]=roles?.first?.label ?? ""}
            if roles?.contains(.corresponding)==true && edits[id]==nil && byline?.corresponding?.isEmpty != false {
                row["correspondenceOverride"]=true
            }
            if let choice=index.decisions[id] {
                // Older readers use this flag. New readers re-evaluate when the group changes.
                if index.excluded(id) {
                    row["superseded"]=true
                    row["computedHistory"]=true
                }
                if choice.manual {
                    manualGroups[choice.group,default:[]].append(papers.count)
                    if choice.current==id || choice.current==nil {
                        row["transferMode"]=choice.current==nil ? "separate":"current"
                    }
                }
            }
            papers.append(row)
        }
        for v in venues {
            for p in v.papers ?? [] {
                append(v.attemptID(p),v.platform,v.displayName,p.number,p.title,p.status,p.byline,p.authorRoles,p.submittedAt,
                       key:v.console,rating:p.averageRating ?? "",assessment:p.overallAssessments?.joined(separator:" / ") ?? "")
            }
        }
        for p in journals {
            guard let state=p.category else {continue}
            append(p.attemptID,p.source,p.publication,p.number,p.title,state,p.byline,p.authorRoles,p.submittedAt,detail:p.status,progress:p.scholarProgress)
            if p.source=="ScholarOne",let site=p.scholarSite {
                let i=papers.count-1
                papers[i]["id"]="ScholarOne|"+site+"|"+p.scholarBase
                papers[i]["scholarSite"]=site
                papers[i]["revision"]=p.revision
                papers[i]["reviewRound"]=p.reviewRound
            }
        }
        for p in trackers {
            let byline=AuthorByline(names:p.firstAuthor.map{[$0]},corresponding:p.correspondingAuthor.map{[$0]},complete:false)
            append(p.attemptID,"Elsevier",p.publication,p.number,p.title,p.category,byline,p.authorRoles,p.submissionDate?.timeIntervalSince1970,detail:p.status,progress:p.progress)
        }
        // Use portable IDs only. Each decision is scoped to the exact set of active attempts.
        for indices in manualGroups.values {
            let ids=indices.compactMap {papers[$0]["id"] as? String}
            guard let first=indices.first(where:{papers[$0]["transferMode"] != nil}) else {continue}
            for i in indices where i != first {papers[i].removeValue(forKey:"transferMode")}
            papers[first]["transferIDs"]=ids
        }
        return try JSONSerialization.data(withJSONObject:["version":1,"author":AuthorRole.trackedNames,
            "conferenceZone":ConferenceClock.normalized(prefs.string(forKey:ConferenceClock.key)),"papers":papers],options:[.sortedKeys])
    }
    @MainActor static func save(venues:[Venue], journals:[IEEEManuscript], trackers:[ElsevierPaper]){
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.json]
        panel.nameFieldStringValue="PaperDeck-"+Date().formatted(.iso8601.year().month().day())+".json"
        panel.message="备份包含论文标题、作者、状态和评分，不含密码或追踪链接。请只在可信设备间传递。"
        panel.prompt="导出"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            let bytes=try data(venues:venues,journals:journals,trackers:trackers)
            try bytes.write(to:url,options:.atomic)
        } catch {NSAlert(error:error).runModal()}
    }
}
