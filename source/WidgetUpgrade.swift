import Foundation
import Darwin

// A WidgetKit timeline reload by itself can leave the previous executable resident
// after the app bundle was replaced. Run once per launch, off the main thread.
enum WidgetUpgrade {
    private static let name = "PaperDeckWidget"
    private static let executable = "Contents/PlugIns/PaperDeckWidget.appex/Contents/MacOS/PaperDeckWidget"

    // Never signal by name. A PID must still belong to the same process and user
    // after checking its original launch path and the state of its executable.
    private struct Instance: Equatable {
        let pid: pid_t
        let seconds, micros: UInt64

        init?(_ pid: pid_t) {
            guard pid > 1, pid != getpid() else { return nil }
            var buffer = [CChar](repeating: 0, count: 64)
            guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0,
                  String(cString: buffer) == name else { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_uid == getuid(), info.pbi_ruid == getuid() else { return nil }
            self.pid = pid
            seconds = info.pbi_start_tvsec
            micros = info.pbi_start_tvusec
        }

        // proc_pidpath follows the actual executable when a bundle is moved.
        // ENOENT is the normal result after the updater deletes the old bundle.
        // Fail closed on permission errors and never stop an intact installation.
        func displaced() -> Bool {
            var path = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(pid, &path, UInt32(path.count)) <= 0 {
                return errno == ENOENT
            }
            let file = String(cString: path)
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
            return file.hasPrefix(trash + "/") && file.hasSuffix(".app/" + executable)
        }

        // macOS ps 'comm' retains the original executable path even after unlink.
        // Request only this PID's executable, never its arguments or environment.
        func launchedFrom(_ expected: String) -> Bool {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["-ww", "-p", String(pid), "-o", "comm="]
            let output = Pipe()
            task.standardOutput = output
            task.standardError = FileHandle.nullDevice
            do { try task.run() } catch { return false }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0, let path = String(data: data, encoding: .utf8) else { return false }
            let launchPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard launchPath.hasPrefix("/"), launchPath.hasSuffix("/" + executable) else { return false }
            // macOS reports /private/tmp and /tmp for the same path in ps and Bundle.
            return URL(fileURLWithPath: launchPath, isDirectory: false).standardizedFileURL.path == expected
        }
    }

    private static func userProcesses() -> [pid_t] {
        let type = UInt32(PROC_UID_ONLY)
        let stride = MemoryLayout<pid_t>.stride
        let bytes = proc_listpids(type, getuid(), nil, 0)
        guard bytes > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(bytes) / stride + 32)
        let size = Int32(pids.count * stride)
        let read = proc_listpids(type, getuid(), &pids, size)
        guard read > 0 else { return [] }
        return Array(pids.prefix(Int(read) / stride))
    }

    @discardableResult
    static func retireDisplaced(in app: Bundle = .main) -> Bool {
        guard app.bundleIdentifier == "app.paperdeck.mac", getuid() != 0 else { return false }
        let target = app.bundleURL.resolvingSymlinksInPath().appendingPathComponent(executable)
        guard let extensionURL = app.builtInPlugInsURL?.appendingPathComponent("PaperDeckWidget.appex") else { return false }
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
        guard !target.path.hasPrefix(trash + "/"),
              target.resolvingSymlinksInPath().path == target.path,
              FileManager.default.isExecutableFile(atPath: target.path),
              let installed = Bundle(url: extensionURL),
              installed.bundleIdentifier == "app.paperdeck.mac.widget",
              let build = app.infoDictionary?["CFBundleVersion"] as? String,
              installed.infoDictionary?["CFBundleVersion"] as? String == build else { return false }
        var retired = [Instance]()
        for pid in userProcesses() {
            guard let candidate = Instance(pid), candidate.displaced(),
                  candidate.launchedFrom(target.path), candidate.displaced(),
                  Instance(pid) == candidate else { continue }
            if kill(pid, SIGTERM) == 0 { retired.append(candidate) }
        }
        // Let WidgetKit retire the old host before requesting the new timeline.
        // Never force-kill an extension, block the UI or touch Notification Center.
        for _ in 0..<30 {
            guard retired.contains(where: { Instance($0.pid) == $0 }) else { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return !retired.isEmpty
    }
}
