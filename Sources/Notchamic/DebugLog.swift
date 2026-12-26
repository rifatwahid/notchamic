import Foundation

/// Tracing for development. It only exists in builds made with `DEBUG_HOOKS=1 scripts/build.sh`, and there it has to be
/// switched on with `-debugLog YES`. Such a build can also be driven by distributed notifications, see
/// `NotchHubController`. Released builds have none of this: it would let other programs see and steer the app.
enum DebugLog {
    #if DEBUG_HOOKS
    static let enabled = UserDefaults.standard.bool(forKey: "debugLog")
    /// Only this user can read it: it holds song titles and session names.
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Notchamic")

    static func write(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent("debug.log")
        let line = Data("\(Date().formatted(date: .omitted, time: .standard)) \(message())\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: file.path, contents: line, attributes: [.posixPermissions: 0o600])
        }
    }
    #else
    static let enabled = false
    static func write(_ message: @autoclosure () -> String) {}
    #endif
}
