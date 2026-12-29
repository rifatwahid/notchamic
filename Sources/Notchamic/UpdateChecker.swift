import AppKit

/// Looks twice a day at most for a newer Notchamic and says so in the notch.
///
/// It only reads the version number from the feed. Downloading, checking the signature and installing is done by
/// Notchamic Updater, a separate program inside the app: see `Sources/NotchamicUpdater`.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    /// The version that can be installed, for example "1.0.3".
    @Published private(set) var available: String?
    /// When the feed was last read.
    @Published private(set) var lastCheck = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    private weak var alerts: AlertCenter?
    private var timer: Timer?
    /// Runs while a message waits for somebody to see it.
    private var waiting: Timer?
    private let defaults = UserDefaults.standard
    private static let halfDay: TimeInterval = 12 * 3_600
    private static let week: TimeInterval = 7 * 86_400

    func start(alerts: AlertCenter) {
        self.alerts = alerts
        // Asks more often whether half a day is over, because the Mac may sleep in between.
        timer = Timer.scheduledTimer(withTimeInterval: 1_800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer?.tolerance = 300
        // After "Skip This Version" there is nothing to offer any more.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.notchamic.updater" else { return }
            MainActor.assumeIsolated {
                if self?.available != nil { self?.offer() }
            }
        }
        // After starting, when the network is up. Starting again soon only offers what was found last time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if Settings.shared.updateChecks { self?.offer() }
            self?.checkIfDue()
        }
    }

    /// Opens the updater, which looks for itself and also says when there is nothing new.
    func openUpdater() {
        let updater = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Notchamic Updater.app")
        Self.clearQuarantine(of: updater)
        // Through the system, not as a child: a child would share Notchamic's permissions.
        NSWorkspace.shared.openApplication(at: updater, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil, let page = URL(string: "https://github.com/rifatwahid/notchamic/releases/latest") else { return }
            NSWorkspace.shared.open(page)
        }
    }

    /// Everything in a downloaded app is marked as such. macOS asked about Notchamic itself and the user allowed it, but
    /// for the updater inside it would ask again, and run it from a temporary place where it cannot find Notchamic.
    private static func clearQuarantine(of app: URL) {
        var paths = [app.path]
        if let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) {
            paths += files.compactMap { ($0 as? URL)?.path }
        }
        for path in paths { removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    private func checkIfDue() {
        guard Settings.shared.updateChecks else { return }
        let last = lastCheck ?? .distantPast
        // A date in the future means that the clock was changed.
        if last > Date() || Date().timeIntervalSince(last) > Self.halfDay { check() }
    }

    private func check() {
        guard let address = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, let url = URL(string: address) else { return }
        Task {
            guard let release = await UpdateFeed.newest(at: url) else { return } // Offline, probably. Tries again later.
            lastCheck = Date()
            defaults.set(lastCheck, forKey: "lastUpdateCheck")
            defaults.set([release.version, release.build, release.minimumSystem], forKey: "newestRelease")
            offer()
        }
    }

    /// Offers the newest release that was found, if it isn't installed.
    private func offer() {
        guard let found = defaults.stringArray(forKey: "newestRelease"), found.count == 3 else { return }
        let release = UpdateFeed.Release(version: found[0], build: found[1], minimumSystem: found[2])
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        waiting?.invalidate()
        available = release.isNewer(than: build) && release.runs(on: ProcessInfo.processInfo.operatingSystemVersion) ? release.version : nil
        if let available { announce(release, available) }
    }

    /// Once for each version, and again a week later. The Update button in the open notch stays.
    private func announce(_ release: UpdateFeed.Release, _ version: String) {
        // "Skip This Version" in the updater, which keeps it in Notchamic's settings.
        guard defaults.string(forKey: "SUSkippedVersion") != release.build else {
            available = nil
            return
        }
        let last = defaults.object(forKey: "updateAlertDate") as? Date ?? .distantPast
        guard defaults.string(forKey: "updateAlertVersion") != version || Date().timeIntervalSince(last) > Self.week else { return }
        // Nobody may be there, or the dashboard is open. Tries until it was shown.
        waiting = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.post(version) }
        }
        waiting?.tolerance = 5
        // After the timer is set, because being shown ends it.
        post(version)
    }

    private func post(_ version: String) {
        guard Settings.shared.updateChecks, Self.isSomebodyThere else { return }
        alerts?.post(IslandAlert(
            symbol: "arrow.down.circle.fill", tint: .brand, title: "Notchamic \(version) is available", detail: "Click to see what's new and update",
            action: { [weak self] in self?.openUpdater() },
            visibleTime: 12,
            onShow: { [weak self] in
                self?.waiting?.invalidate()
                self?.defaults.set(version, forKey: "updateAlertVersion")
                self?.defaults.set(Date(), forKey: "updateAlertDate")
            }
        ))
    }

    /// The screen is unlocked and the Mac was used in the last 20 seconds.
    private static var isSomebodyThere: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        guard session?["CGSSessionScreenIsLocked"] as? Bool != true, let anyInput = CGEventType(rawValue: ~0) else { return false }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) < 20
    }
}

/// Reads the newest release from the update feed, `docs/appcast.xml` on the website.
enum UpdateFeed {
    struct Release: Equatable {
        var version = ""
        var build = ""
        var minimumSystem = ""

        func isNewer(than installed: String) -> Bool {
            guard let new = Int(build), let old = Int(installed) else { return false }
            return new > old
        }

        func runs(on system: OperatingSystemVersion) -> Bool {
            let needed = minimumSystem.split(separator: ".").compactMap { Int($0) }
            return ![system.majorVersion, system.minorVersion, system.patchVersion].lexicographicallyPrecedes(needed)
        }
    }

    static func newest(at url: URL) async -> Release? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_000_000 else { return nil }
        return newest(in: data)
    }

    static func newest(in data: Data) -> Release? {
        let reader = Reader(), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        // The version is shown in the notch, so it has to look like one.
        return reader.releases
            .filter { Int($0.build) != nil && (1..<16).contains($0.version.count) && $0.version.allSatisfy { "0123456789.".contains($0) } }
            .max { Int($0.build) ?? 0 < Int($1.build) ?? 0 }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var releases: [Release] = []
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            text = ""
            if name == "item" { releases.append(Release()) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard !releases.isEmpty else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "sparkle:version": releases[releases.count - 1].build = value
            case "sparkle:shortVersionString": releases[releases.count - 1].version = value
            case "sparkle:minimumSystemVersion": releases[releases.count - 1].minimumSystem = value
            default: break
            }
        }
    }
}
