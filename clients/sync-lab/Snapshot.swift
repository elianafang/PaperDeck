import Foundation
import CryptoKit

// Local integration target only. No network or filesystem access.
struct SnapshotWriter {
    struct Pair {
        let channel = UUID().uuidString.lowercased()
        let read = SymmetricKey(size:.bits256)
        let write = SymmetricKey(size:.bits256)
        let encryption = SymmetricKey(size:.bits256)
        var reader:[String:String] {
            ["channel":channel, "read":read.withUnsafeBytes{Data($0).base64EncodedString()},
             "key":encryption.withUnsafeBytes{Data($0).base64EncodedString()}]
        }
    }
    // Explicit projection. Never sync the account vault, sessions, links, notes or free-form metadata.
    private struct Paper: Codable {
        let source:String, title:String, id:String, venue:String, status:String
        let number:String?, date:String?, detail:String?, role:String?, rating:String?, assessment:String?
        let transferMode:String?, transferIDs:[String]?, computedHistory:Bool?
        let corresponding:[String]?, authors:[String]?, partial:Bool?, correspondenceOverride:Bool?, superseded:Bool?
    }
    private struct Snapshot: Codable {
        let version:Int, author:String?, conferenceZone:String?, papers:[Paper]
    }
    struct Envelope:Codable {
        let channel:String, revision:Int, expires:Int, sealed:String
    }
    let pair:Pair
    func seal(_ backup:Data,revision:Int,expires:Int) throws -> Envelope {
        guard revision>0,backup.count<=850000 else {throw CocoaError(.fileReadCorruptFile)}
        let contents=try JSONDecoder().decode(Snapshot.self,from:backup)
        guard contents.version==1,!contents.papers.isEmpty,contents.papers.count<=1000 else {throw CocoaError(.fileReadCorruptFile)}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.withoutEscapingSlashes]
        let snapshot=try encoder.encode(contents)
        let context=Data("paperdeck.v1|\(pair.channel)|\(revision)|\(expires)".utf8)
        let box=try AES.GCM.seal(snapshot,using:pair.encryption,authenticating:context)
        guard let data=box.combined else {throw CocoaError(.fileWriteUnknown)}
        return Envelope(channel:pair.channel,revision:revision,expires:expires,sealed:data.base64EncodedString())
    }
}
