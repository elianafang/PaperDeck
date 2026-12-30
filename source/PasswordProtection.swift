import AppKit
import CommonCrypto
import CryptoKit
import Security

// One encrypted envelope per app; the unlock key exists only in this process.
// No automatic import of old Keychain items. A missing file means session-only.
struct AccountVault: Sendable {
    static let minimumPasswordLength = 4
    static func acceptsNewPassword(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count >= minimumPasswordLength
    }

    struct Profile: Codable, Sendable, Equatable {
        let id: UUID
        let portal: Portal
        let name: String
        var alias: String
        var enabled: Bool
    }
    struct Extra: Codable, Sendable, Equatable {
        let profile: Profile
        let secret: AccountSecret
    }
    struct Accounts: Codable, Sendable, Equatable {
        var review: AccountSecret?
        var ieee: AccountSecret?
        var springer: AccountSecret?
        var taylor: AccountSecret?, wiley: AccountSecret?, cmt: AccountSecret?, frontiers: AccountSecret?
        var extras:[Extra]?
        var aliases:[String:String]?
        var empty: Bool { review == nil && ieee == nil && springer == nil && taylor == nil && wiley == nil && cmt == nil && frontiers == nil && (extras ?? []).isEmpty }
    }
    // Display metadata only. It is never a source of credentials for website sign-in.
    struct Names: Codable, Sendable {
        var review:String?, ieee:String?, springer:String?, taylor:String?, wiley:String?, cmt:String?, frontiers:String?
        var extras:[Profile]?
        var aliases:[String:String]?
        init(_ accounts:Accounts) {
            extras=accounts.extras?.map(\.profile)
            aliases=accounts.aliases
            review=accounts.review?.account
            ieee=accounts.ieee?.account
            springer=accounts.springer?.account
            taylor=accounts.taylor?.account
            wiley=accounts.wiley?.account
            cmt=accounts.cmt?.account
            frontiers=accounts.frontiers?.account
        }
        private struct Index:Codable {let revision:Data;let names:Names}
        private static func path(_ file:URL)->URL {file.appendingPathExtension("names")}
        static func read(at file:URL) -> Self? {
            guard let data=try? Data(contentsOf:file), let stored=try? Data(contentsOf:path(file)),
                  let index=try? JSONDecoder().decode(Index.self,from:stored),
                  index.revision==Data(SHA256.hash(data:data)) else {return nil}
            return index.names
        }
        func cache(at file:URL, revision:Data) {
            let target=Self.path(file)
            let tmp=file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            defer {try? FileManager.default.removeItem(at:tmp)}
            guard let bytes=try? JSONEncoder().encode(Index(revision:revision,names:self)),
                  FileManager.default.createFile(atPath:tmp.path,contents:bytes,attributes:[.posixPermissions:0o600]) else {return}
            _=rename(tmp.path,target.path)
        }
        static func clear(at file:URL) {try? FileManager.default.removeItem(at:path(file))}
    }
    private static let header = Data("PaperDeckAccounts.v1".utf8)
    static var location:URL {
        let id = Bundle.main.bundleIdentifier ?? "app.paperdeck.mac"
        return FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent(id,isDirectory:true).appendingPathComponent("accounts.v1")
    }
    let file: URL
    private let salt: Data
    private let key: SymmetricKey
    private let snapshot: Data?

    private init(file:URL, salt:Data, key:SymmetricKey, snapshot:Data?) {
        self.file=file;self.salt=salt;self.key=key;self.snapshot=snapshot
    }
    private static func derive(_ text:String, salt:Data) throws -> SymmetricKey {
        guard !text.isEmpty, salt.count==16 else { throw SubmissionReadError("请输入 App 密码") }
        var output = [UInt8](repeating:0,count:32)
        defer { output.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        let status=text.withCString { input in
            salt.withUnsafeBytes { bytes in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),input,text.utf8.count,
                    bytes.bindMemory(to:UInt8.self).baseAddress,16,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    600_000,&output,32)
            }
        }
        guard status==kCCSuccess else { throw SubmissionReadError("暂时无法保护登录信息") }
        return SymmetricKey(data:output)
    }
    static func create(_ password:String, at file:URL, replacing old:Self?=nil) throws -> Self {
        guard acceptsNewPassword(password) else {
            throw SubmissionReadError("请设置至少 \(minimumPasswordLength) 个字符的 App 密码")
        }
        var bytes=[UInt8](repeating:0,count:16)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes)==errSecSuccess else {
            throw SubmissionReadError("无法设置 App 密码")
        }
        let salt=Data(bytes)
        return Self(file:file,salt:salt,key:try derive(password,salt:salt),snapshot:old?.snapshot)
    }
    static func unlock(_ password:String, at file:URL) throws -> (Self, Accounts) {
        let data=try Data(contentsOf:file)
        guard data.starts(with:header),data.count>=header.count+16+28 else {
            throw SubmissionReadError("本机账号文件格式异常，原文件已保留")
        }
        let salt=Data(data.dropFirst(header.count).prefix(16))
        let vault=Self(file:file,salt:salt,key:try derive(password,salt:salt),snapshot:data)
        do {
            let accounts=try vault.decode(data)
            Names(accounts).cache(at:file,revision:Data(SHA256.hash(data:data)))
            return (vault,accounts)
        }
        catch { throw SubmissionReadError("App 密码不正确或账号文件损坏，未改动原文件") }
    }
    private func decode(_ data:Data) throws -> Accounts {
        let box=try AES.GCM.SealedBox(combined:data.dropFirst(Self.header.count+16))
        let clear=try AES.GCM.open(box,using:key,authenticating:Self.header+salt)
        return try JSONDecoder().decode(Accounts.self,from:clear)
    }
    private func checkCurrent() throws {
        if let snapshot {
            guard try Data(contentsOf:file)==snapshot else { throw SubmissionReadError("账号文件已更新，请重启 PaperDeck 后再试") }
        } else if FileManager.default.fileExists(atPath:file.path) {
            throw SubmissionReadError("已有加密账号，请先解锁，未覆盖原文件")
        }
    }
    func currentRevision() throws -> Data? {
        try checkCurrent()
        return snapshot.map {Data(SHA256.hash(data:$0))}
    }
    func saving(_ accounts:Accounts) throws -> Self {
        let box=try AES.GCM.seal(JSONEncoder().encode(accounts),using:key,authenticating:Self.header+salt)
        guard let combined=box.combined else { throw SubmissionReadError("加密失败，未保存") }
        let bytes=Self.header+salt+combined
        guard try decode(bytes)==accounts else { throw SubmissionReadError("加密核对失败，未保存") }
        let fm=FileManager.default
        let directory=file.deletingLastPathComponent()
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let temp=directory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        guard fm.createFile(atPath:temp.path,contents:bytes,attributes:[.posixPermissions:0o600]),
              try Data(contentsOf:temp)==bytes else { throw SubmissionReadError("未能写入本机账号，请检查磁盘空间和权限") }
        try checkCurrent()
        if snapshot == nil { try fm.moveItem(at:temp,to:file) }
        else if rename(temp.path,file.path) != 0 { throw SubmissionReadError("未能更新本机账号，仍保留原文件") }
        Names(accounts).cache(at:file,revision:Data(SHA256.hash(data:bytes)))
        return Self(file:file,salt:salt,key:key,snapshot:bytes)
    }
    func remove() throws {
        try checkCurrent()
        if snapshot != nil { try FileManager.default.removeItem(at:file); Names.clear(at:file) }
    }
}
