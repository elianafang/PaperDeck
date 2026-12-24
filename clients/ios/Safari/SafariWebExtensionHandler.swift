import Foundation
import SafariServices
import WidgetKit

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    static func importList(_ request:[String:Any])->[String:Any] {
        guard let source=request["source"] as? String,let payload=request["payload"] as? String else {
            return ["ok":false,"reason":"invalid"]
        }
        do {
            let count=try Shared.enqueue(payload,source:source)
            if count>0 {WidgetCenter.shared.reloadTimelines(ofKind:Digest.kind)}
            return ["ok":true,"count":count]
        } catch Shared.InboxError.full {
            return ["ok":false,"reason":"full"]
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {
            return ["ok":false,"reason":"invalid"]
        } catch {
            return ["ok":false,"reason":"storage"]
        }
    }

    func beginRequest(with context:NSExtensionContext) {
        let reply = NSExtensionItem()
        let item=context.inputItems.first as? NSExtensionItem
        let result=Self.importList(item?.userInfo?[SFExtensionMessageKey] as? [String:Any] ?? [:])
        reply.userInfo = [SFExtensionMessageKey:result]
        context.completeRequest(returningItems:[reply])
    }
}
