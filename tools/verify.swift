import Foundation
@main struct Verify {
    static func main() throws {
        let args = CommandLine.arguments
        let env = try Data(contentsOf: URL(fileURLWithPath:args[1]))
        let release = try Release.verified(env)
        let archive = try Data(contentsOf: URL(fileURLWithPath:args[2]))
        try release.verify(archive)
        var damaged = archive
        damaged[0] ^= 1
        guard (try? release.verify(damaged)) == nil else { fatalError("accepted bad hash") }
        var envelope = try JSONDecoder().decode([String:Data].self,from:env)
        envelope["payload"]![0] ^= 1
        guard (try? Release.verified(JSONEncoder().encode(envelope))) == nil else { fatalError("accepted bad signature") }
        print("Verified \(release.version) build \(release.build). Rejected altered metadata and ZIP.")
        if args.contains("--install-test") {
            guard ProcessInfo.processInfo.environment["HOME"]!.hasPrefix("/private/tmp/paperdeck.") else { fatalError() }
            try Updater.install(archive)
        }
    }
}
