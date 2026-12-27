import AppKit

/// Anonymous statistics, only for those who turned them on in Settings: once a day, this Mac adds itself to a few sums.
///
/// `Report` is everything that is ever sent. There is no ID in it, so reports cannot be linked with each other or with
/// anybody. The other side, which keeps only the sums, is in `statistics/`.
@MainActor
final class Statistics {
    static let shared = Statistics()

    struct Report: Encodable, Equatable {
        /// 1.0.4
        var app: String
        /// 27.3
        var macos: String
        /// apple or intel
        var chip: String
        /// notch, island or none
        var screen: String
        /// Makes it possible to count Macs per month without recognizing them.
        var firstThisMonth: Bool
    }

    /// Without an address in Info.plist there are no statistics, and no switch for them.
    static let address: URL? = {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "StatisticsURL") as? String, let url = URL(string: text) else { return nil }
        #if DEBUG_HOOKS
        if url.host == "localhost" { return url }
        #endif
        return url.scheme == "https" ? url : nil
    }()

    private var timer: Timer?
    private var isSending = false
    private let defaults = UserDefaults.standard

    func start() {
        guard Self.address != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1_800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sendIfDue() }
        }
        timer?.tolerance = 300
        // Not right after starting: the network may not be up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in self?.sendIfDue() }
    }

    func setSharing(_ isOn: Bool) {
        Settings.shared.shareStatistics = isOn
        if isOn { sendIfDue() }
    }

    /// Exactly what this Mac would send, for the switch in Settings.
    var summary: String {
        let report = makeReport()
        let screen = ["notch": "a notch", "island": "a Dynamic Island"][report.screen] ?? "no notch or island"
        return "Notchamic \(report.app), macOS \(report.macos), \(report.chip == "apple" ? "Apple silicon" : "Intel"), \(screen), and if it is the first time this month"
    }

    // MARK: Sending

    /// Days and months are counted in UTC, as on the other side.
    static func day(of date: Date) -> String { String(date.ISO8601Format().prefix(10)) }

    private func makeReport() -> Report {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var isApple: Int32 = 0, size = MemoryLayout<Int32>.size
        sysctlbyname("hw.optional.arm64", &isApple, &size, nil, 0)
        let geometry = NotchGeometry.preferredScreen().map { NotchGeometry(screen: $0) }
        return Report(
            app: UpdateChecker.current, macos: "\(system.majorVersion).\(system.minorVersion)", chip: isApple == 1 ? "apple" : "intel",
            screen: geometry?.hasIsland == true ? "island" : geometry?.hasNotch == true ? "notch" : "none",
            firstThisMonth: defaults.string(forKey: "statisticsSent")?.prefix(7) != Self.day(of: Date()).prefix(7)
        )
    }

    private func sendIfDue() {
        let today = Self.day(of: Date())
        guard Settings.shared.shareStatistics, !isSending, defaults.string(forKey: "statisticsSent") != today,
              let address = Self.address, let body = try? JSONEncoder().encode(makeReport()) else { return }
        isSending = true
        var request = URLRequest(url: address, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The default would add the exact system build and language.
        request.setValue("Notchamic", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        Task {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            let session = URLSession(configuration: configuration)
            let response = try? await session.data(for: request).1 as? HTTPURLResponse
            session.finishTasksAndInvalidate()
            // Otherwise it tries again in half an hour.
            if response?.statusCode == 204 { defaults.set(today, forKey: "statisticsSent") }
            DebugLog.write("statistics: \(String(decoding: body, as: UTF8.self)) -> \(response?.statusCode ?? 0)")
            isSending = false
        }
    }
}
