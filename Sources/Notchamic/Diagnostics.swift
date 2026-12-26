import AppKit

enum Diagnostics {
    /// Screen width, strip height and cutout width in points, and whether that is an island.
    /// The notch figures are approximate; the first island row was measured.
    private static let displays: [(name: String, screen: CGFloat, inset: CGFloat, width: CGFloat, island: Bool)] = [
        ("Island 1800 (measured)", 1800, 47.5, 70, true),
        ("Island 1512", 1512, 40, 59, true),
        ("Island 1352", 1352, 35.5, 53, true),
        ("Notch 14-inch, 1512", 1512, 32, 185, false),
        ("Notch 14-inch, 1800", 1800, 38, 220, false),
        ("Notch 14-inch, 1147", 1147, 24, 140, false),
        ("Notch 16-inch, 1728", 1728, 32, 185, false),
        ("Notch 16-inch, 2056", 2056, 38, 220, false),
        ("Notch Air 13-inch, 1470", 1470, 32, 179, false),
        ("Notch Air 15-inch, 1710", 1710, 32, 180, false),
    ]

    static func checkDisplays() -> Bool {
        var isFine = true
        for display in displays {
            let cutout = Cutout(screenWidth: display.screen, inset: display.inset, width: display.width)
            // The cutout must end where the menu bar strip ends, and only an island floats.
            let ok = cutout.isIsland == display.island
                && cutout.topInset + cutout.size.height == display.inset
                && (cutout.topInset > 0) == display.island
            isFine = isFine && ok
            print("\(ok ? "ok  " : "FAIL") \(display.name): \(cutout.isIsland ? "island" : "notch") top=\(cutout.topInset) size=\(cutout.size)")
        }
        return isFine
    }

    #if DEBUG_HOOKS
    /// Prints permissions, display geometry and every menu bar item the scanner can see.
    static func dump(to path: String?) {
        var lines: [String] = []
        lines.append("accessibility: \(Permissions.accessibilityGranted)")
        lines.append("screenRecording: \(Permissions.screenRecordingGranted)")

        MainActor.assumeIsolated {
            for screen in NSScreen.screens {
                lines.append("screen \(screen.localizedName) frame=\(screen.frame) notchRight=\(String(describing: screen.auxiliaryTopRightArea)) top=\(MenuBarScanner.topY(of: screen))")
            }
        }

        let items = MenuBarScanner.scan()
        lines.append("items: \(items.count)")
        for item in items.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            lines.append("- \(item.appName) | \(item.title) | id=\(item.id) | frame=\(item.frame) | window=\(item.windowID.map(String.init) ?? "-")")
        }

        let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            let layer = window[kCGWindowLayer as String] as? Int ?? -1
            guard layer >= 24 && layer <= 26 else { continue }
            lines.append("window L\(layer) \(window[kCGWindowOwnerName as String] ?? "?") pid=\(window[kCGWindowOwnerPID as String] ?? "?") id=\(window[kCGWindowNumber as String] ?? "?") \(window[kCGWindowBounds as String] ?? "")".replacingOccurrences(of: "\n", with: " "))
        }

        MainActor.assumeIsolated {
            guard let screen = NotchGeometry.preferredScreen() else { return }
            let hidden = MenuBarScanner.hiddenItems(in: items, on: screen)
            lines.append("hidden on \(screen.localizedName): \(hidden.map(\.appName))")
        }

        let started = Date()
        let records = ClaudeLogScanner().refresh(days: 14)
        let summary = ClaudeAggregator.summarize(records, plan: .auto)
        lines.append("claude: records=\(records.count) block=\(summary.blockTokens)/\(summary.limit) blockEnd=\(String(describing: summary.blockEnd)) today=\(summary.today) week=\(summary.week) daily=\(summary.daily.map(\.tokens)) models=\(summary.models.prefix(3).map { "\($0.name):\($0.tokens)" }) scan=\(String(format: "%.2f", Date().timeIntervalSince(started)))s")
        let codex = CodexLogScanner().summarize(days: 14)
        lines.append("codex: today=\(codex.today) week=\(codex.week) limits=\(codex.limits.count)")

        let text = lines.joined(separator: "\n") + "\n"
        print(text, terminator: "")
        if let path {
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
    #endif
}
