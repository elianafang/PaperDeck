import Foundation
import SafariServices
import WidgetKit

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context:NSExtensionContext) {
        let reply = NSExtensionItem()
        var result: [String:Any] = ["ok":false]
        if let item = context.inputItems.first as? NSExtensionItem,
           let request = item.userInfo?[SFExtensionMessageKey] as? [String:Any],
           let source = request["source"] as? String, let payload = request["payload"] as? String,
           let n = try? Shared.enqueue(payload, source:source) {
            result = ["ok":true,"count":n]
            WidgetCenter.shared.reloadTimelines(ofKind:Digest.kind)
        }
        reply.userInfo = [SFExtensionMessageKey:result]
        context.completeRequest(returningItems:[reply])
    }
}
