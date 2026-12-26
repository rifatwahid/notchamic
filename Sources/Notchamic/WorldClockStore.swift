import Foundation

@MainActor
final class WorldClockStore: ObservableObject {
    nonisolated static let choices: [(city: String, id: String)] = [
        ("New York", "America/New_York"), ("Los Angeles", "America/Los_Angeles"), ("São Paulo", "America/Sao_Paulo"),
        ("London", "Europe/London"), ("Berlin", "Europe/Berlin"), ("Rome", "Europe/Rome"), ("Istanbul", "Europe/Istanbul"),
        ("Dubai", "Asia/Dubai"), ("Dhaka", "Asia/Dhaka"), ("Mumbai", "Asia/Kolkata"), ("Singapore", "Asia/Singapore"),
        ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"), ("UTC", "UTC"),
    ]

    /// Every time zone, by the first part of its name.
    static let regions: [(name: String, ids: [String])] = {
        let zones = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }
        return Dictionary(grouping: zones) { String($0.prefix { $0 != "/" }) }
            .map { (name: $0.key, ids: $0.value.sorted { city(for: $0) < city(for: $1) }) }
            .sorted { $0.name < $1.name }
    }()

    @Published private(set) var zoneIDs: [String]
    private let key = "worldClocks"

    init() {
        zoneIDs = UserDefaults.standard.stringArray(forKey: key) ?? ["America/New_York", "Europe/London", "Asia/Tokyo"]
    }

    func add(_ id: String) {
        guard !zoneIDs.contains(id), zoneIDs.count < 12 else { return }
        zoneIDs.append(id)
        save()
    }

    func replace(_ old: String, with new: String) {
        guard !zoneIDs.contains(new), let index = zoneIDs.firstIndex(of: old) else { return }
        zoneIDs[index] = new
        save()
    }

    func remove(_ id: String) {
        zoneIDs.removeAll { $0 == id }
        save()
    }

    nonisolated static func city(for id: String) -> String {
        choices.first { $0.id == id }?.city ?? id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
    }

    private func save() {
        UserDefaults.standard.set(zoneIDs, forKey: key)
    }
}
