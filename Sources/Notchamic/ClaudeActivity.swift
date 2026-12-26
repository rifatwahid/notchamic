import AppKit
import SwiftUI

/// Tells when a Claude Code session finishes or waits for an answer.
///
/// Claude Code keeps one small file per running session in `~/.claude/sessions`, with its name
/// and whether it is busy. Reading those needs no hooks and changes nothing in Claude's
/// settings. The files are not documented, so anything unexpected in them is ignored.
@MainActor
final class ClaudeActivity {
    private struct Session: Decodable {
        let sessionId: String
        let status: String?
        let name: String?
        let cwd: String?
        let entrypoint: String?
        let waitingFor: String?
    }

    /// Answers shorter than this do not need an announcement.
    private static let shortTurn: TimeInterval = 8
    private static let desktopApp = "com.anthropic.claudefordesktop"

    private let alerts: AlertCenter
    private let folder: URL
    private var timer: Timer?
    private var modified: [URL: Date] = [:]
    private var states: [String: (status: String, since: Date)] = [:]

    init(alerts: AlertCenter) {
        self.alerts = alerts
        // The override is for testing: `-claudeSessionsDir <folder>`.
        if let path = UserDefaults.standard.string(forKey: "claudeSessionsDir") {
            folder = URL(fileURLWithPath: path)
        } else {
            folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
        }
    }

    func update() {
        timer?.invalidate()
        timer = nil
        modified = [:]
        states = [:]
        guard Settings.shared.claudeAlerts else { return }
        scan(announce: false)
        setPaused(false)
    }

    func setPaused(_ paused: Bool) {
        timer?.invalidate()
        timer = nil
        guard !paused, Settings.shared.claudeAlerts else { return }
        // Without Claude Code there is nothing to see, but it may be installed later.
        let isUsed = FileManager.default.fileExists(atPath: folder.path)
        timer = Timer.scheduledTimer(withTimeInterval: isUsed ? 1 : 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scan(announce: true)
                if !isUsed { self?.setPaused(false) }
            }
        }
        timer?.tolerance = 0.3
    }

    private func scan(announce: Bool) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
        ))?.filter { $0.pathExtension == "json" } ?? []
        for file in files {
            // `URL` caches these values, so ask a fresh one.
            guard let date = try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified[file] != date else { continue }
            guard let data = try? Data(contentsOf: file),
                  let session = try? JSONDecoder().decode(Session.self, from: data), let status = session.status else { continue }
            modified[file] = date

            let before = states[session.sessionId]
            guard before?.status != status else { continue }
            states[session.sessionId] = (status, Date())
            DebugLog.write("claude session: \(before?.status ?? "new") -> \(status) waitingFor=\(session.waitingFor ?? "-")")
            if announce, let before { announceChange(of: session, from: before, to: status) }
        }
        let known = Set(files)
        modified = modified.filter { known.contains($0.key) }
    }

    private func announceChange(of session: Session, from before: (status: String, since: Date), to status: String) {
        let isDesktop = session.entrypoint == "claude-desktop"
        let name = session.name ?? session.cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Claude Code"
        var open: (@MainActor () -> Void)?
        if isDesktop { open = { Self.openDesktopApp() } }

        switch status {
        case "busy":
            return
        case "idle":
            guard before.status == "busy", Date().timeIntervalSince(before.since) >= Self.shortTurn else { return }
            // Whoever is looking at Claude sees that it is done.
            if isDesktop, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.desktopApp { return }
            alerts.post(IslandAlert(symbol: "checkmark.circle.fill", tint: .green, title: "Claude is done", detail: name, action: open))
        default:
            // Anything else means that it stopped for a question or a permission.
            alerts.post(IslandAlert(symbol: "hand.raised.fill", tint: .orange, title: "Claude needs you", detail: name, action: open))
        }
    }

    private static func openDesktopApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: desktopApp) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
