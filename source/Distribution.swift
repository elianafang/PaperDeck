import Foundation
import CryptoKit

struct Release: Decodable {
    let version: String
    let build: Int
    let sha256: String
    let bytes: Int
    // Older signed feeds did not include release notes.
    let notes: [String]?
    var highlights: [String] {
        Array((notes ?? []).filter {
            (1...56).contains($0.count) && !$0.contains(where: { $0.isNewline })
        }.prefix(6))
    }
    static let website = URL(string: "https://paperdeck.pilab.work/")!
    static let publisher = "wPbpdK+6mjbDeR9AnveIQMCwvHW4QI3yXSlh6K3h4Nw="
    var archive: URL { Self.website.appendingPathComponent("releases/PaperDeck-\(version).zip") }

    static func verified(_ data: Data) throws -> Self {
        struct Envelope: Decodable { let payload: Data; let signature: Data }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: publisher)!)
        guard key.isValidSignature(envelope.signature, for: envelope.payload) else { throw URLError(.cannotDecodeContentData) }
        let r = try JSONDecoder().decode(Self.self, from: envelope.payload)
        guard r.version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              r.build > 0, (1...8_000_000).contains(r.bytes) else { throw URLError(.badServerResponse) }
        return r
    }

    func verify(_ data: Data) throws {
        guard data.count == bytes, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256
        else { throw URLError(.cannotDecodeContentData) }
    }
}
