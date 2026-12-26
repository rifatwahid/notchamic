import AppKit
import Sparkle

// Notchamic Updater: shows what is new, downloads it, checks its signature and replaces Notchamic. Sparkle does the work.
//
// It is an app of its own because Sparkle only loads with library validation turned off. In Notchamic itself that would
// let other programs run their code with Notchamic's permissions. This one has no permissions to misuse.

@MainActor
final class UpdaterDelegate: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    private var updater: SPUUpdater?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Notchamic.app/Contents/Helpers/Notchamic Updater.app
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let notchamic = Bundle(url: app), notchamic.bundleIdentifier == "com.notchamic.app" else { return NSApp.terminate(nil) }

        // The feed, the public key and the version all come from Notchamic's Info.plist.
        let driver = SPUStandardUserDriver(hostBundle: notchamic, delegate: nil)
        let updater = SPUUpdater(hostBundle: notchamic, applicationBundle: notchamic, userDriver: driver, delegate: self)
        self.updater = updater
        do {
            try updater.start()
            updater.checkForUpdates()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    /// Started again while it is open: brings its window to the front.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if updater?.canCheckForUpdates == true { updater?.checkForUpdates() }
        return false
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let delegate = UpdaterDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { NSApplication.shared.run() }
}
