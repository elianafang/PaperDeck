import Foundation

/// Parse pasted input locally. Only reconstructed URLs may ever be navigated or saved.
enum ElsevierLinks {
    static let china = "webapps.elsevier.cn"
    static let manager = "www.editorialmanager.com"
    static let query = URL(string:"https://webapps.elsevier.cn/st-wechat/manuscript-query")!
    static let statusPath = "/st-wechat/manuscript-status"

    static func secure(_ u: URLComponents) -> Bool {
        u.scheme?.lowercased()=="https" && u.user==nil && u.password==nil && (u.port==nil || u.port==443)
    }
    static func chinaURL(_ id: String) -> URL? {
        guard id.range(of:"^[A-Za-z0-9_-]{1,160}$",options:.regularExpression) != nil else {return nil}
        return URL(string:"https://\(china)\(statusPath)?id=\(id)")
    }
    static func journalURL(_ code: String) -> URL? {
        guard code.range(of:"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$",options:.regularExpression) != nil else {return nil}
        return URL(string:"https://\(manager)/\(code.lowercased())/")
    }
    static func destination(_ text:String) -> URL? {
        guard text.utf8.count<=32768 else {return nil}
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        // One URL only. Never pick a random UUID out of a message or an unrelated URL.
        let links=value.replacingOccurrences(of:"&amp;",with:"&")
            .components(separatedBy:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"<>\"'「」（）")))
            .filter { $0.lowercased().hasPrefix("https://") }
        guard links.count==1 else {return nil}
        var link=links[0].trimmingCharacters(in:CharacterSet(charactersIn:".,。，；;"))
        for _ in 0...2 {
            guard !link.contains("\\"), let u=URLComponents(string:link), secure(u),
                  let host=u.host?.lowercased() else {return nil}
            if host==china {
                if ["/st-wechat","/st-wechat/","/st-wechat/manuscript-query"].contains(u.path) {return query}
                guard u.path==statusPath, let ids=u.queryItems?.filter({$0.name=="id"}), ids.count==1,
                      let id=ids[0].value else {return nil}
                return chinaURL(id)
            }
            if [manager,"editorialmanager.com"].contains(host),
               let code=u.percentEncodedPath.split(separator:"/").first {
                // Discard one-time links, actions, and session IDs. Enter through the journal home.
                return journalURL(String(code))
            }
            guard host=="safelinks.protection.outlook.com" || host.hasSuffix(".safelinks.protection.outlook.com"),
                  let fields=u.queryItems?.filter({$0.name=="url"}), fields.count==1,
                  let inner=fields.first?.value else {return nil}
            link=inner
        }
        return nil
    }
}
