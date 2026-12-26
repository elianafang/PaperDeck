import Foundation
import CryptoKit

enum KeyClient {
    private final class Reply: @unchecked Sendable {
        let ready = DispatchSemaphore(value:0)
        private let lock=NSLock()
        private var done=false
        private(set) var data:Data?
        func finish(_ value:Data?) {
            lock.lock()
            defer {lock.unlock()}
            guard !done else {return}
            data=value
            done=true
            ready.signal()
        }
    }
    // Called only by the account worker. The service owns random keys only.
    static func request(_ operation:String, id:UUID) -> Data? {
        let link=NSXPCConnection(serviceName:Peer.service)
        link.setCodeSigningRequirement(Peer.server)
        link.remoteObjectInterface=NSXPCInterface(with:DeviceKeyAPI.self)
        let reply=Reply()
        link.interruptionHandler={reply.finish(nil)}
        link.invalidationHandler={reply.finish(nil)}
        link.resume()
        defer {link.invalidate()}
        guard let service=link.remoteObjectProxyWithErrorHandler({_ in reply.finish(nil)}) as? DeviceKeyAPI else {return nil}
        service.request(operation,item:id.uuidString) {reply.finish($0)}
        guard reply.ready.wait(timeout:.now()+8) == .success else {return nil}
        return reply.data
    }
}
