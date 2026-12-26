import Foundation
import Security
import CoreGraphics
import CryptoKit

private final class DeviceKeys: NSObject, NSXPCListenerDelegate, DeviceKeyAPI {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(Peer.client)
        connection.exportedInterface = NSXPCInterface(with: DeviceKeyAPI.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    private var unlocked: Bool {
        guard let s = CGSessionCopyCurrentDictionary() as? [String:Any] else { return false }
        return s["kCGSSessionOnConsoleKey"] as? Bool == true &&
               s["kCGSessionLoginDoneKey"] as? Bool == true &&
               s["CGSSessionScreenIsLocked"] as? Bool != true
    }

    private let lock = NSLock()
    func request(_ operation: String, item: String, reply: @escaping (Data?) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard let id = UUID(uuidString:item), unlocked else { reply(nil); return }
        var query: [String:Any] = [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:Peer.service,
            kSecAttrAccount as String:id.uuidString
        ]
        switch operation {
        case "create":
            let bytes = SymmetricKey(size:.bits256).withUnsafeBytes { Data($0) }
            query[kSecAttrLabel as String]="PaperDeck"
            query[kSecValueData as String]=bytes
            guard SecItemAdd(query as CFDictionary,nil)==errSecSuccess else {reply(nil);return}
            reply(bytes)
        case "read":
            query[kSecReturnData as String]=true
            var result:CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary,&result)==errSecSuccess,
                  let bytes=result as? Data, bytes.count==32, unlocked else {reply(nil);return}
            reply(bytes)
        case "remove":
            reply(SecItemDelete(query as CFDictionary)==errSecSuccess ? Data() : nil)
        default: reply(nil)
        }
    }
}

// Dedicated process. Never allow interactive Keychain dialogs during refresh.
guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {exit(1)}
private let delegate = DeviceKeys()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
