import Foundation

// The conference URL segment is the durable key. A paper number alone is
// unique neither across CMT conferences nor across conference platforms.
struct CMTConsole: Decodable, Equatable {
    static let home = URL(string:"https://cmt3.research.microsoft.com/")!
    static func url(_ site:String) -> URL? {
        guard site.range(of:#"^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$"#, options:.regularExpression) != nil,
              !["user","account","admin","api","submission","conference","conferences","home","help","docs"].contains(site.lowercased())
        else { return nil }
        return home.appendingPathComponent(site, isDirectory:true)
    }
    enum Kind:String, Decodable {
        case wait, login, list, author, role, partial, empty, emptyAuthor, selectMine, unsupported, untrusted
    }
    struct Row:Decodable, Equatable {
        let number, title:String
        let status:PaperStatus?
        let authors:[String]
    }
    let kind:Kind
    let sites:[String]?
    let partial:Bool?
    let site:String?
    let rows:[Row]?

    func targetSites(previous:[Venue]) -> [String] {
        // Revisit linked consoles when CMT paginates the conference list.
        var seen=Set<String>()
        let prior=previous.filter(\.isCMT).map{String($0.console.dropFirst(4))}
        return ((sites ?? []) + prior).filter{Self.url($0) != nil && seen.insert($0.lowercased()).inserted}
    }

    func venue(expected:String?, previous:[Venue]) throws -> Venue {
        guard kind == .author, let site, Self.url(site) != nil,
              expected == nil || expected?.lowercased() == site.lowercased(),
              let rows, !rows.isEmpty, Set(rows.map(\.number)).count == rows.count else {
            throw SubmissionReadError("未能确认 CMT 作者控制台，已保留本机记录")
        }
        let key="cmt:"+site.lowercased()
        let old=previous.first{$0.console.lowercased()==key}
        let papers=try rows.map { row in
            guard !row.title.isEmpty, row.number.range(of:#"^[0-9]{1,12}$"#,options:.regularExpression) != nil
            else { throw SubmissionReadError("CMT 稿件信息不完整") }
            let prior=old?.papers?.first{ $0.number==row.number }
            let byline=row.authors.isEmpty ? prior?.byline : AuthorByline(names:row.authors,complete:true)
            // A status column can disappear between refreshes. Never roll back
            // a known decision just because the portal omitted it this time.
            let state = row.status ?? prior?.status ?? .pending
            var paper=Paper(byline:byline, number:row.number,title:row.title,status:state,
                            reviews:nil,averageRating:nil,submittedAt:prior?.submittedAt)
            paper.reassign()
            return paper
        }
        let name=site.replacingOccurrences(of:#"(?<=[A-Za-z])(?=20\d\d$)"#,with:" ",options:.regularExpression)
        return Venue(name:old?.name ?? name,detail:"",console:old?.console ?? "cmt:"+site,
                     pending:0,withdrawn:0,rejected:0,papers:papers)
    }
}
