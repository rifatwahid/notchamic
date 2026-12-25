import AppKit
import IOKit.pwr_mgt

/// One-tap utilities for the Tools page.
@MainActor
final class QuickActions: ObservableObject {
    @Published private(set) var keepAwake = false
    @Published private(set) var darkMode = false
    @Published private(set) var muted = false
    @Published private(set) var message: String?

    private var assertionID: IOPMAssertionID = 0
    private var sampler: NSColorSampler?

    func refresh() {
        darkMode = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
        muted = Self.run("output muted of (get volume settings)")?.booleanValue ?? false
    }

    func toggleKeepAwake() {
        if keepAwake {
            IOPMAssertionRelease(assertionID)
            keepAwake = false
        } else {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Notchamic keep awake" as CFString,
                &assertionID
            )
            keepAwake = result == kIOReturnSuccess
        }
    }

    func toggleDarkMode() {
        _ = Self.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    func toggleMute() {
        _ = Self.run("set volume output muted (not (output muted of (get volume settings)))")
        refresh()
    }

    func screenshot() {
        launch("/usr/sbin/screencapture", ["-ic"])
        flash("Selection copied to clipboard")
    }

    func copyTextFromScreen() {
        ScreenOCR.run { [weak self] result in self?.flash(result) }
    }

    func sleepDisplay() {
        launch("/usr/bin/pmset", ["displaysleepnow"])
    }

    func pickColor() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let self, let color = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            self.flash("Copied \(hex)")
        }
    }

    func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }

    private func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }

    private static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}
