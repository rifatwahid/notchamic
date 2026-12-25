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
        ])
        autoCollapseSeconds = defaults.double(forKey: "autoCollapseSeconds")
        collapseOnLaunch = defaults.bool(forKey: "collapseOnLaunch")
        hotkeyEnabled = defaults.bool(forKey: "hotkeyEnabled")
        hoverEnabled = defaults.bool(forKey: "hoverEnabled")
        powerAlerts = defaults.bool(forKey: "powerAlerts")
        bluetoothAlerts = defaults.bool(forKey: "bluetoothAlerts")
        claudeAlerts = defaults.bool(forKey: "claudeAlerts")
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
