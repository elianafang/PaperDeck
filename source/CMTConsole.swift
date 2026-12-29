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
    // A timeout must not look like an empty console. Return a fixed reason
    // and layout flags only, without copying any page text into diagnostics.
    enum Waiting: String, Decodable {
        case loading, verification, denied, archived, otherRole, author, authorGrid, error, blank, unknown
        var hint: String {
            switch self {
            case .verification: return "CMT 要求安全验证，请点 ↗ 在官网完成"
            case .denied: return "CMT 拒绝访问，请点 ↗ 检查官网提示"
            case .archived: return "会议已关闭或归档，已保留本机记录"
            case .otherRole: return "请切换至 Author Console 后点「读取投稿」"
            case .author, .authorGrid: return "作者列表未能完整读取，请在官网检查筛选和分页"
            case .loading, .blank: return "会议页面加载超时，已保留本机记录"
            case .error: return "会议页面报错，已保留本机记录"
            case .unknown: return "未读到 CMT 作者列表，请在官网进入 Author Console 后点「读取投稿」"
            }
        }
    }
    struct Incomplete: LocalizedError {
        let reason: Waiting
        var errorDescription: String? { reason.hint }
        var stop: Bool { reason == .verification || reason == .denied }
    }
    static let diagnose = #"""
    if (window !== window.top || location.origin !== 'https://cmt3.research.microsoft.com') return [];
    const visible = e => e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
    const sel = s => Array.from(document.querySelectorAll(s)).filter(visible);
    const body = (document.body?.innerText || '').trim();
    const titles = sel('h1,h2,h3,h4,h5,[role=heading],.page-header,.page-title').map(e=>e.innerText.trim());
    const isAuthor = titles.some(t=>/^Author Console\b/i.test(t));
    const grid = sel('table,[role=grid]').length>0;
    const flags = [isAuthor, grid, titles.length>0, /\/Submission(?:\/|$)/i.test(location.pathname),
      /\bAuthor Console\b/i.test(body), /\b(?:paper|submission) id\b/i.test(body),
      /\b(?:new submission|create submission)\b/i.test(body), /\b(?:no|zero|0)\b/i.test(body),
      /\b(?:contact chairs|track chairs)\b/i.test(body), /\b(?:disabled|inactive|not available|unavailable|expired)\b/i.test(body),
      /\b(?:role|reviewer|chair)\b/i.test(body), sel('[role=alert],.alert-danger,.modal').length>0,
      /\/(?:Error|Home|Account|User)(?:\/|$)/i.test(location.pathname)];
    function classify() {
      if (sel('input[autocomplete="one-time-code"],iframe[title*="captcha" i],iframe[title*="challenge" i]').length ||
          /verify (?:that )?you are (?:a )?human|security verification|enter (?:the )?verification code/i.test(body)) return 'verification';
      if (/\b(?:access (?:is )?denied|not authorized|unauthorized access|permission denied|do not have (?:access|permission))\b/i.test(body)) return 'denied';
      if (/\b(?:conference(?: site)? (?:is |has been |was )?(?:closed|archived|disabled|deactivated|inactive|removed|no longer (?:active|available))|conference (?:does not exist|not found))\b/i.test(body)) return 'archived';
      if (!body) return 'blank';
      if (/\b(?:unexpected error|an error (?:has )?occurred|internal server error|page not found|something went wrong)\b/i.test(body)) return 'error';
      if (sel('[aria-busy=true],.loading-overlay,.blockUI.blockOverlay').length || document.readyState !== 'complete') return 'loading';
      if (isAuthor) return grid ? 'authorGrid' : 'author';
      if (/\b(?:chair|reviewer|editor) console\b/i.test(body)) return 'otherRole';
      return 'unknown';
    }
    return [classify(), ...flags.map(x=>x?'1':'0')];
    """#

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
