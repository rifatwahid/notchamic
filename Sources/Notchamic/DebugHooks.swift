#if DEBUG_HOOKS
import AppKit

/// Drives the hub from a script, for testing. See `DebugLog` for how to get these.
///
/// Every hook is a distributed notification called `notchamic.debug.<name>`.
extension NotchHubController {
    func installDebugHooks() {
        guard DebugLog.enabled else { return }
        var hooks: [String: @MainActor () -> Void] = [
            "expand": { [weak self] in self?.expand(sticky: true) },
            "collapse": { [weak self] in self?.collapse() },
            "snapshot": { [weak self] in self?.writeSnapshot() },
            "playpause": { [weak self] in self?.models.music.playPause() },
            "back10": { [weak self] in self?.models.music.skip(by: -10) },
            "alert": { [weak self] in
                self?.models.alerts.post(IslandAlert(symbol: "bolt.fill", tint: .green, title: "Charger connected", detail: "Battery at 80%"))
            },
            "alertclick": { [weak self] in self?.models.alerts.activate() },
            "hiding": { Settings.shared.iconHiding.toggle() },
            "icon": { Settings.shared.menuBarIcon.toggle() },
            "hide": { [weak self] in self?.manager.toggleExpandedInPlace() },
            "tray": { [weak self] in self?.manager.dropdown.toggle() },
            "trayclick": { [weak self] in self?.manager.dropdown.activateFirst() },
            "settings": { SettingsWindowController.shared.show() },
        ]
        for page in NotchPage.allCases { hooks["page.\(page.rawValue)"] = { [weak self] in self?.state.page = page } }
        for (name, action) in hooks {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("notchamic.debug.\(name)"), object: nil, queue: .main
            ) { _ in MainActor.assumeIsolated { action() } }
        }
    }

    /// Renders the hub to `hub.png` in the log folder. What is behind the glass is missing there.
    private func writeSnapshot() {
        guard let view = panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: DebugLog.folder.appendingPathComponent("hub.png"))
    }
}
#endif
