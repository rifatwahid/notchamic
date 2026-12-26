import Foundation

/// How much of the Claude plan is used, as the Claude desktop app last saw it.
///
/// The app writes a line to `plan-usage-history.json` whenever it asks for the plan's usage,
/// for example when its usage card is opened. These are the plan's real percentages, but they
/// can be old, so `date` always has to be shown with them.
struct PlanUsage: Equatable {
    let date: Date
    let fiveHour: Int?
    let weekly: Int?

    /// Later than this the five-hour figure says little about now.
    private static let freshFor: TimeInterval = 3_600

    func isFresh(now: Date = Date()) -> Bool { now.timeIntervalSince(date) < Self.freshFor }

    /// "now", "12m ago", "3h ago" or "2d ago".
    func age(now: Date = Date()) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        switch minutes {
        case 0: return "now"
        case ..<60: return "\(minutes)m ago"
        case ..<1_440: return "\(minutes / 60)h ago"
        default: return "\(minutes / 1_440)d ago"
        }
    }

    private struct File: Decodable {
        struct Sample: Decodable {
            let t: Double
            let u: [String: Double]
        }
        let samples: [Sample]
    }

    static func read(now: Date = Date()) -> PlanUsage? {
        // The override is for testing: `-planUsageFile <file>`.
        let url = UserDefaults.standard.string(forKey: "planUsageFile").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data),
              let last = file.samples.max(by: { $0.t < $1.t }) else { return nil }
        let date = Date(timeIntervalSince1970: last.t / 1_000)
        // A week later even the weekly figure has started over.
        guard (-3_600..<7 * 86_400).contains(now.timeIntervalSince(date)) else { return nil }
        return PlanUsage(date: date, fiveHour: last.u["fh"].map { Int($0.asPercent.rounded()) }, weekly: last.u["sd"].map { Int($0.asPercent.rounded()) })
    }
}
