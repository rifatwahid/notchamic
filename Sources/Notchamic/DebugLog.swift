import Foundation

/// Opt-in tracing for hover problems:
///   defaults write com.notchamic.app debugLog -bool true
/// Writes to /tmp/notchamic-debug.log. Also exposes expand/collapse over
/// distributed notifications so the hub can be driven without a pointer.
enum DebugLog {
    static let enabled = UserDefaults.standard.bool(forKey: "debugLog")
    private static let path = "/tmp/notchamic-debug.log"

    static func write(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(message())\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
