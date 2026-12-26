import Foundation

/// Everything the notch hub shows. Each card observes its own model.
@MainActor
final class HubModels {
    let clipboard = ClipboardStore()
    let music = MusicController()
    let files = FileTrayStore()
    let focus = FocusModel()
    let battery = BatteryMonitor()
    let notes = NotesStore()
    let stats = SystemStats()
    let actions = QuickActions()
    let reminders = RemindersStore()
    let clocks = WorldClockStore()
    let devices = DeviceBatteries()
    let downloads = DownloadsStore()
    let ai = AIUsageStore()
    let alerts = AlertCenter()

    init() {
        actions.announce = { [weak alerts] symbol, title, detail in
            alerts?.post(IslandAlert(symbol: symbol, tint: .brand, title: title, detail: detail))
        }
    }
}
