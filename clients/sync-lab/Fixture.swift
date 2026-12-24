import Foundation
@main
struct Fixture {
    static func main() throws {
        let pair=SnapshotWriter.Pair(), writer=SnapshotWriter(pair:pair)
        let source=Data(#"{"version":1,"author":"Sample","password":"never-send","papers":[{"source":"IEEE","title":"模拟论文🌸","id":"sample","venue":"TMM","status":"pending","url":"private-link","note":"personal","authors":["Sample"]}]}"#.utf8)
        let deadline=Int(Date().timeIntervalSince1970)+3600
        let updated=Data(String(decoding:source,as:UTF8.self).replacingOccurrences(of:"pending",with:"accepted").utf8)
        let packets=try [writer.seal(source,revision:1,expires:deadline),
                         writer.seal(updated,revision:2,expires:deadline)]
        // Test process receives both devices' values in memory. No printed pairing material.
        let obj:[String:Any]=["pair":pair.reader,"writer":pair.write.withUnsafeBytes{Data($0).base64EncodedString()},
            "packets":try JSONSerialization.jsonObject(with:JSONEncoder().encode(packets))]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:obj))
    }
}
