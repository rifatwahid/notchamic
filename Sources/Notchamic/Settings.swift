import Foundation
import ServiceManagement

@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    private let defaults = UserDefaults.standard

    /// Seconds before an expanded menu bar folds back. 0 disables auto-collapse.
    @Published var autoCollapseSeconds: Double {
        didSet { defaults.set(autoCollapseSeconds, forKey: "autoCollapseSeconds") }
    }

    @Published var collapseOnLaunch: Bool {
        didSet { defaults.set(collapseOnLaunch, forKey: "collapseOnLaunch") }
    }

    /// Open the notch hub when the pointer rests on the notch.
    @Published var hoverEnabled: Bool {
        didSet { defaults.set(hoverEnabled, forKey: "hoverEnabled") }
    }

    @Published var hotkeyEnabled: Bool {
        didSet {
            defaults.set(hotkeyEnabled, forKey: "hotkeyEnabled")
            NotificationCenter.default.post(name: .notchamicHotkeySettingChanged, object: nil)
        }
    }

    // What may drop out of the notch by itself.
    @Published var powerAlerts: Bool {
        didSet { defaults.set(powerAlerts, forKey: "powerAlerts") }
    }

    @Published var bluetoothAlerts: Bool {
        didSet {
            defaults.set(bluetoothAlerts, forKey: "bluetoothAlerts")
            NotificationCenter.default.post(name: .notchamicAlertSettingsChanged, object: nil)
        }
    }

    @Published var claudeAlerts: Bool {
        didSet {
            defaults.set(claudeAlerts, forKey: "claudeAlerts")
            NotificationCenter.default.post(name: .notchamicAlertSettingsChanged, object: nil)
        }
    }

    /// Notchamic's own icon hiding: the divider and the tray. Off until somebody turns it on: it needs the Accessibility
    /// permission, and from macOS 27 on, macOS tucks away icons that do not fit by itself.
    @Published var iconHiding: Bool {
        didSet { defaults.set(iconHiding, forKey: "iconHiding") }
    }

    /// Keep what is copied for the clipboard page. Off, only pinned entries stay.
    @Published var clipboardHistory: Bool {
        didSet { defaults.set(clipboardHistory, forKey: "clipboardHistory") }
    }

    /// List the newest downloads. Reading that folder needs a permission, so it waits for a click.
    @Published var recentDownloads: Bool {
        didSet { defaults.set(recentDownloads, forKey: "recentDownloads") }
    }

    /// Ask music apps and browsers what they play, where macOS doesn't tell. Needs a permission for each of them.
    @Published var musicScripting: Bool {
        didSet { defaults.set(musicScripting, forKey: "musicScripting") }
    }

    /// Screenshots or text from the screen were wanted, so a missing permission for them is worth showing.
    @Published var usedScreenCapture: Bool {
        didSet { defaults.set(usedScreenCapture, forKey: "usedScreenCapture") }
    }

    /// Share anonymous statistics. Off until the user turns it on, see `Statistics`.
    @Published var shareStatistics: Bool {
        didSet { defaults.set(shareStatistics, forKey: "shareStatistics") }
    }

    /// Look twice a day for a new version.
    @Published var updateChecks: Bool {
        didSet { defaults.set(updateChecks, forKey: "updateChecks") }
    }

    /// Notchamic's own icon in the menu bar. Off by default: the notch opens everything.
    @Published var menuBarIcon: Bool {
        didSet { defaults.set(menuBarIcon, forKey: "menuBarIcon") }
    }

    /// Hiding icons needs it, to list them and as the end of the hidden part.
    var showsMenuBarIcon: Bool { menuBarIcon || iconHiding }

    static let macOSHidesIcons = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

    /// How see-through the open panel is, from 0 (black) to 1 (only blurred).
    @Published var transparency: Double {
        didSet { defaults.set(transparency, forKey: "transparency") }
    }

    /// Dashboard cards that are turned off. The others show up when they have something to show.
    @Published var hiddenCards: Set<String> {
        didSet { defaults.set(hiddenCards.sorted(), forKey: "hiddenCards") }
    }

    @Published private(set) var launchAtLogin: Bool

    private init() {
        defaults.register(defaults: [
            "autoCollapseSeconds": 10.0,
            "collapseOnLaunch": true,
            "hotkeyEnabled": true,
            "hoverEnabled": true,
            "powerAlerts": true,
            "bluetoothAlerts": true,
            "claudeAlerts": true,
            "transparency": 0.7,
            "menuBarIcon": false,
            "clipboardHistory": true,
            "updateChecks": true,
            "iconHiding": false,
        ])
        // Versions up to 1.0.2 asked for everything at once. What people already use there stays on.
        if defaults.bool(forKey: "hasSeenWelcome"), defaults.object(forKey: "asksOnlyWhenNeeded") == nil {
            defaults.set(true, forKey: "recentDownloads")
            defaults.set(true, forKey: "musicScripting")
            if !Self.macOSHidesIcons, defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["iconHiding"] == nil {
                defaults.set(true, forKey: "iconHiding")
            }
        }
        defaults.set(true, forKey: "asksOnlyWhenNeeded")
        autoCollapseSeconds = defaults.double(forKey: "autoCollapseSeconds")
        collapseOnLaunch = defaults.bool(forKey: "collapseOnLaunch")
        hotkeyEnabled = defaults.bool(forKey: "hotkeyEnabled")
        hoverEnabled = defaults.bool(forKey: "hoverEnabled")
        powerAlerts = defaults.bool(forKey: "powerAlerts")
        bluetoothAlerts = defaults.bool(forKey: "bluetoothAlerts")
        claudeAlerts = defaults.bool(forKey: "claudeAlerts")
        iconHiding = defaults.bool(forKey: "iconHiding")
        menuBarIcon = defaults.bool(forKey: "menuBarIcon")
        clipboardHistory = defaults.bool(forKey: "clipboardHistory")
        updateChecks = defaults.bool(forKey: "updateChecks")
        shareStatistics = defaults.bool(forKey: "shareStatistics")
        recentDownloads = defaults.bool(forKey: "recentDownloads")
        musicScripting = defaults.bool(forKey: "musicScripting")
        usedScreenCapture = defaults.bool(forKey: "usedScreenCapture")
        transparency = min(max(defaults.double(forKey: "transparency"), 0), 1)
        hiddenCards = Set(defaults.stringArray(forKey: "hiddenCards") ?? [])
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Notchamic: launch at login failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

extension Notification.Name {
    static let notchamicAlertSettingsChanged = Notification.Name("notchamicAlertSettingsChanged")
    static let notchamicHotkeySettingChanged = Notification.Name("notchamicHotkeySettingChanged")
}
