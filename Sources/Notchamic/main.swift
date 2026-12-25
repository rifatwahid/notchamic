import AppKit

// `Notchamic --dump [file]` prints what the scanner sees and exits. It is handy for
// debugging permissions and menu bar layout without starting the UI.
if let flag = CommandLine.arguments.firstIndex(of: "--dump") {
    let path = CommandLine.arguments.count > flag + 1 ? CommandLine.arguments[flag + 1] : nil
    Diagnostics.dump(to: path)
    exit(0)
}

// `Notchamic --check-displays` checks the notch and island measures of known displays.
if CommandLine.arguments.contains("--check-displays") {
    exit(Diagnostics.checkDisplays() ? 0 : 1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
