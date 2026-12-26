import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var manager: MenuBarManager?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let manager = MenuBarManager()
        manager.start()
        self.manager = manager

        hotKey = HotKey { [weak manager] in manager?.hotkeyPressed() }
        applyHotkeySetting()
        NotificationCenter.default.addObserver(
            forName: .notchamicHotkeySettingChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyHotkeySetting() }
        }

        // First run: show what there is. Later only if hiding icons is on but cannot work.
        let seenKey = "hasSeenWelcome"
        if !UserDefaults.standard.bool(forKey: seenKey) || (Settings.shared.iconHiding && !Permissions.accessibilityGranted) {
            UserDefaults.standard.set(true, forKey: seenKey)
            SettingsWindowController.shared.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    private func applyHotkeySetting() {
        if Settings.shared.hotkeyEnabled {
            hotKey?.register()
        } else {
            hotKey?.unregister()
        }
    }
}
