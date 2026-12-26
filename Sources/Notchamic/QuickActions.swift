import AppKit
import IOKit.pwr_mgt

/// One-tap utilities for the Tools page.
@MainActor
final class QuickActions: ObservableObject {
    @Published private(set) var keepAwake = false
    @Published private(set) var darkMode = false
    @Published private(set) var muted = false

    /// Shows what happened. The hub is closed by then, so it drops out of the notch.
    var announce: ((_ symbol: String, _ title: String, _ detail: String) -> Void)?

    private var assertionID: IOPMAssertionID = 0
    private var sampler: NSColorSampler?

    func refresh() {
        darkMode = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
        AppleScript.queue.async {
            let muted = AppleScript.run("output muted of (get volume settings)").descriptor?.booleanValue ?? false
            Task { @MainActor [weak self] in self?.muted = muted }
        }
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
        refresh()
        if Appearance.setDark(!darkMode) {
            darkMode.toggle()
            return
        }
        AppleScript.queue.async {
            AppleScript.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        }
    }

    func toggleMute() {
        AppleScript.queue.async { AppleScript.run("set volume output muted (not (output muted of (get volume settings)))") }
        // Runs after it, on the same queue.
        refresh()
    }

    func screenshot() {
        Settings.shared.usedScreenCapture = true
        let before = NSPasteboard.general.changeCount
        launch("/usr/sbin/screencapture", ["-ic"]) { [weak self] in
            // Unchanged after Escape.
            guard NSPasteboard.general.changeCount != before else { return }
            self?.announce?("camera.viewfinder", "Screenshot copied", "Paste it anywhere")
        }
    }

    func copyTextFromScreen() {
        Settings.shared.usedScreenCapture = true
        ScreenOCR.run { [weak self] title, detail in self?.announce?("text.viewfinder", title, detail) }
    }

    func sleepDisplay() {
        launch("/usr/bin/pmset", ["displaysleepnow"])
    }

    func pickColor() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let color = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()), Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            MainActor.assumeIsolated { self?.announce?("eyedropper", "Color copied", hex) }
        }
    }

    private func launch(_ path: String, _ arguments: [String], onExit: (@MainActor @Sendable () -> Void)? = nil) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.terminationHandler = { _ in Task { @MainActor in onExit?() } }
        try? process.run()
    }
}
