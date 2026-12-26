import Foundation

/// Runs AppleScript. Scripts must not run at the same time, so all of them share one queue.
/// A script can take a while, for example while macOS asks for permission: never wait for it on the main thread.
enum AppleScript {
    struct Outcome {
        var descriptor: NSAppleEventDescriptor?
        /// The user denied, or has not yet allowed, Automation access.
        var denied = false
        var text: String? { descriptor?.stringValue }
    }

    static let queue = DispatchQueue(label: "notchamic.applescript")

    /// Call on `queue`.
    @discardableResult
    static func run(_ source: String) -> Outcome {
        dispatchPrecondition(condition: .onQueue(queue))
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            DebugLog.write("script error: \(error[NSAppleScript.errorNumber] ?? "?") \(error[NSAppleScript.errorMessage] ?? "")")
            return Outcome(descriptor: nil, denied: (error[NSAppleScript.errorNumber] as? Int) == -1743)
        }
        return Outcome(descriptor: result, denied: false)
    }

    /// Text for use between quotes in a script.
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
