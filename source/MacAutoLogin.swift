import Foundation
import Security
import CryptoKit
import CoreGraphics

// Separate from the account editor. The Keychain holds only a random device key,
// never the App password or the key that opens accounts.v1.
enum MacAutoLogin {
    private static let mutex = NSLock()
    private struct Envelope: Codable {
        let id: UUID
        let box: Data
        var service: String?
    }
    static var unlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String:Any] else { return false }
        return session["kCGSSessionOnConsoleKey"] as? Bool == true &&
               session["kCGSessionLoginDoneKey"] as? Bool == true &&
               session["CGSSessionScreenIsLocked"] as? Bool != true
    }
    static func file(_ vault:URL) -> URL { vault.deletingLastPathComponent().appendingPathComponent("automatic-login.v1") }
    static var configured:Bool {
        FileManager.default.fileExists(atPath:file(AccountVault.location).path)
    }
    private static func envelope(_ target:URL) throws -> Envelope {
        try JSONDecoder().decode(Envelope.self,from:Data(contentsOf:target))
    }
    private static let unavailable = SubmissionReadError("自动登录不可用，请解锁 Mac 或在首选项重新保存账号")
    #if PAPERDECK_DEVICE_SERVICE
    private static let backend:String? = Peer.service
    private static func silent<T>(_ body:() throws -> T) throws -> T {
        mutex.lock()
        defer {mutex.unlock()}
        return try body()
    }
    private static func load(_ id:UUID) throws -> SymmetricKey {
        guard let data=KeyClient.request("read",id:id),data.count==32 else {throw unavailable}
        return SymmetricKey(data:data)
    }
    private static func discard(_ id:UUID) {
        _=KeyClient.request("remove",id:id)
    }
    private static func create(_ id:UUID) throws -> SymmetricKey {
        guard let data=KeyClient.request("create",id:id),data.count==32 else {throw unavailable}
        let key=SymmetricKey(data:data)
        guard let check=try? load(id), check==key else {discard(id);throw unavailable}
        return key
    }
    #else
    private static let backend:String? = nil
    // The direct-download Mac app has no provisioned Keychain access group.
    // Use only its own local login-keychain items. Suppress legacy ACL dialogs
    // even after an update with a different signing identity.
    private static func item(_ id:UUID) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"app.paperdeck.mac.autologin.v1",
         kSecAttrAccount as String:id.uuidString]
    }
    private static func silent<T>(_ body:() throws -> T) throws -> T {
        mutex.lock()
        defer {mutex.unlock()}
        var previous: DarwinBoolean = false
        guard SecKeychainGetUserInteractionAllowed(&previous)==errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false)==errSecSuccess else {throw unavailable}
        defer {SecKeychainSetUserInteractionAllowed(previous.boolValue)}
        return try body()
    }
    private static func load(_ id:UUID) throws -> SymmetricKey {
        var query=item(id)
        query[kSecReturnData as String]=true
        var value:CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&value)==errSecSuccess,
              let bytes=value as? Data, bytes.count==32 else {throw unavailable}
        return SymmetricKey(data:bytes)
    }
    private static func discard(_ id:UUID) {
        // The previous ciphertext has been replaced or deleted first. Even if a
        // former signature owns this key, no old login remains in the app.
        SecItemDelete(item(id) as CFDictionary)
    }
    private static func create(_ id:UUID) throws -> SymmetricKey {
        let key=SymmetricKey(size:.bits256)
        var query=item(id)
        query[kSecAttrLabel as String]="PaperDeck"
        query[kSecValueData as String]=key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(query as CFDictionary,nil)==errSecSuccess else {throw unavailable}
        guard let check=try? load(id), check==key else {discard(id);throw unavailable}
        return key
    }
    #endif
    static func replace(_ accounts:AccountVault.Accounts, vault:AccountVault?, at location:URL) throws {
        let target=file(location)
        guard !accounts.empty || FileManager.default.fileExists(atPath:target.path) else {return}
        try silent {
            let prior=(try? envelope(target)).flatMap { $0.service == backend ? $0 : nil }
            if accounts.empty {
                if FileManager.default.fileExists(atPath:target.path) {try FileManager.default.removeItem(at:target)}
                if let prior {discard(prior.id)}
                return
            }
            guard unlocked, let vault, vault.file==location, let revision=try vault.currentRevision() else {throw unavailable}
            let existing=prior.flatMap { entry in (try? load(entry.id)).map { (entry.id,$0) } }
            let id=existing?.0 ?? UUID()
            let key=try existing?.1 ?? create(id)
            do {
                let bytes=try JSONEncoder().encode(accounts)
                let box=try AES.GCM.seal(bytes,using:key,authenticating:revision)
                guard let combined=box.combined, unlocked else {throw unavailable}
                let data=try JSONEncoder().encode(Envelope(id:id,box:combined,service:backend))
                _=try vault.currentRevision()
                let tmp=target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at:tmp) }
                guard FileManager.default.createFile(atPath:tmp.path, contents:data, attributes:[.posixPermissions:0o600]),
                      unlocked, rename(tmp.path,target.path)==0 else {throw unavailable}
            } catch {
                if existing==nil {discard(id)}
                throw error
            }
            if let prior, prior.id != id {discard(prior.id)}
        }
    }
    // Re-enroll only previously enabled portals. Do not change the editor vault,
    // copy its password to Keychain, or expose any credentials to the UI.
    static func restore(password:String, enabled:Set<Portal>, at location:URL) throws {
        guard unlocked, FileManager.default.fileExists(atPath:file(location).path)
        else { throw unavailable }
        let (vault, stored)=try AccountVault.unlock(password,at:location)
        let selected=AccountVault.Accounts(review:enabled.contains(.openReview) ? stored.review:nil,
                                           ieee:enabled.contains(.ieee) ? stored.ieee:nil,
                                           springer:enabled.contains(.springer) ? stored.springer:nil,
                                           taylor:enabled.contains(.taylor) ? stored.taylor:nil,
                                           wiley:enabled.contains(.wiley) ? stored.wiley:nil,
                                           cmt:enabled.contains(.cmt) ? stored.cmt:nil,
                                           frontiers:enabled.contains(.frontiers) ? stored.frontiers:nil, extras:stored.extras?.filter(\.profile.enabled))
        guard !selected.empty, unlocked else {throw unavailable}
        try replace(selected,vault:vault,at:location)
    }
    // Legacy vaults contain no separate names. Return only the names of
    // accounts previously opted into silent sign-in. Never prompt here.
    static func displayNames(at location:URL) -> AccountVault.Names? {
        if let names=AccountVault.Names.read(at:location) {return names}
        return try? silent {
            let accounts=try loadAccounts(at:location)
            return AccountVault.Names(accounts)
        }
    }
    private static func loadAccounts(at location:URL) throws -> AccountVault.Accounts {
        guard unlocked else {throw unavailable}
        let revision=Data(SHA256.hash(data:try Data(contentsOf:location)))
        let entry=try envelope(file(location))
        guard entry.service==backend else {throw unavailable}
        let key=try load(entry.id)
        let clear=try AES.GCM.open(AES.GCM.SealedBox(combined:entry.box),using:key,authenticating:revision)
        let accounts=try JSONDecoder().decode(AccountVault.Accounts.self,from:clear)
        guard unlocked else {throw unavailable}
        return accounts
    }
    static func read(_ portal:Portal, at location:URL, accountID:UUID?=nil) throws -> AccountSecret {
        return try silent {
            let accounts=try loadAccounts(at:location)
            if let accountID {
                guard unlocked, let item=accounts.extras?.first(where:{
                    $0.profile.id == accountID && $0.profile.portal == portal && $0.profile.enabled
                }) else {throw unavailable}
                return item.secret
            }
            let selected:AccountSecret?
            switch portal {
            case .openReview:selected=accounts.review
            case .ieee:selected=accounts.ieee
            case .springer:selected=accounts.springer
            case .taylor:selected=accounts.taylor
            case .wiley:selected=accounts.wiley
            case .bmj, .scholarOne: selected=nil
            case .frontiers:selected=accounts.frontiers
            case .cmt:selected=accounts.cmt
            }
            guard let record=selected, unlocked else {throw unavailable}
            return record
        }
    }
}
