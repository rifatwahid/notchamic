import AppKit

#if DEBUG_HOOKS
// `Notchamic --dump [file]` prints what the scanner sees and exits. It is handy for debugging permissions and menu bar
// layout without starting the UI. Not in released builds, where any program could use the app's permissions with it.
if let flag = CommandLine.arguments.firstIndex(of: "--dump") {
    let path = CommandLine.arguments.count > flag + 1 ? CommandLine.arguments[flag + 1] : nil
    Diagnostics.dump(to: path)
    exit(0)
}
#endif

// `Notchamic --check-displays` checks the notch and island measures of known displays.
if CommandLine.arguments.contains("--check-displays") {
    exit(Diagnostics.checkDisplays() ? 0 : 1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.mainMenu = AppMenu.make()
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
