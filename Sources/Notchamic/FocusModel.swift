import AppKit
import EventKit
import SwiftUI

/// Calendar and pomodoro timer models used by the dashboard.
@MainActor
final class FocusModel: ObservableObject {
    let calendar = CalendarStore()
    let pomodoro = PomodoroModel()
}

// MARK: Calendar

@MainActor
final class CalendarStore: ObservableObject {
    struct Event: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: NSColor
        let joinURL: URL?
    }

    enum Status { case unknown, denied, ready }

    @Published private(set) var events: [Event] = []
    @Published private(set) var status: Status = .unknown

    /// The next timed event that has not finished yet.
    var nextEvent: Event? {
        let now = Date()
        return events.first { !$0.isAllDay && $0.end > now }
    }

    /// What comes after the next event, for the compact list.
    var following: [Event] {
        guard let next = nextEvent else { return events.filter(\.isAllDay) }
        return events.filter { $0.id != next.id && ($0.isAllDay ? Calendar.current.isDateInToday($0.start) : $0.start >= next.start) }
    }

    private let store = EKEventStore()

    func reload() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            status = .ready
            load()
        case .notDetermined:
            Task { [weak self] in
                let granted = (try? await self?.store.requestFullAccessToEvents()) ?? false
                guard let self else { return }
                self.status = granted ? .ready : .denied
                if granted { self.load() }
            }
        default:
            status = .denied
        }
    }

    /// First video-call link found in an event's URL, location or notes.
    static func meetingLink(in fields: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "around.co", "gotomeeting.com", "bluejeans.com"]
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for field in fields {
            guard let field else { continue }
            let range = NSRange(field.startIndex..., in: field)
            for match in detector.matches(in: field, options: [], range: range) {
                // Whole names only: "evilzoom.us" must not pass for "zoom.us".
                if let url = match.url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
                   hosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                    return url
                }
            }
        }
        return nil
    }

    private func load() {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: start) else { return }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate >= now || $0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .map {
                Event(
                    // A repeating event has the same identifier every day.
                    id: "\($0.eventIdentifier ?? UUID().uuidString)|\($0.startDate.timeIntervalSince1970)",
                    title: $0.title ?? "Untitled",
                    start: $0.startDate,
                    end: $0.endDate,
                    isAllDay: $0.isAllDay,
                    color: $0.calendar?.color ?? .systemBlue,
                    joinURL: Self.meetingLink(in: [$0.url?.absoluteString, $0.location, $0.notes])
                )
            }
    }
}

// MARK: Pomodoro

@MainActor
final class PomodoroModel: ObservableObject {
    enum Phase: String, CaseIterable, Identifiable {
        case focus = "Focus"
        case shortBreak = "Short break"
        case longBreak = "Long break"

        var id: String { rawValue }
    }

    static let focusChoices = [15, 25, 45, 60, 90]

    /// Length of a focus round. A round that is under way gets longer or shorter with it.
    @Published private(set) var focusMinutes: Int

    func setFocusMinutes(_ minutes: Int) {
        let elapsed = length(of: .focus) - remaining
        focusMinutes = minutes
        defaults.set(minutes, forKey: "focusMinutes")
        guard phase == .focus else { return }
        remaining = max(60, length(of: .focus) - max(0, elapsed))
        if isRunning { endDate = Date().addingTimeInterval(remaining) }
    }

    private func length(of phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(focusMinutes * 60)
        case .shortBreak: return 5 * 60
        case .longBreak: return 15 * 60
        }
    }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval
    @Published private(set) var isRunning = false
    @Published private(set) var completedToday: Int

    private var endDate: Date?
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        let saved = defaults.integer(forKey: "focusMinutes")
        focusMinutes = saved > 0 ? saved : 25
        remaining = TimeInterval((saved > 0 ? saved : 25) * 60)
        completedToday = Self.savedCount(defaults)
    }

    /// The count starts over at midnight, also while the app keeps running.
    func refreshDay() { completedToday = Self.savedCount(defaults) }

    private static func savedCount(_ defaults: UserDefaults) -> Int {
        defaults.string(forKey: "pomodoroDay") == dayKey() ? defaults.integer(forKey: "pomodoroCount") : 0
    }

    /// Nobody is using the timer: a fresh focus round that has not been started.
    var isIdle: Bool { phase == .focus && !isRunning && remaining == length(of: phase) }

    var progress: Double {
        1 - remaining / length(of: phase)
    }

    func select(_ phase: Phase) {
        stopTimer()
        self.phase = phase
        remaining = length(of: phase)
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func start() {
        guard !isRunning else { return }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        guard isRunning else { return }
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        stopTimer()
    }

    func reset() {
        select(phase)
    }

    func skip() {
        advance()
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            NSSound(named: "Glass")?.play()
            if phase == .focus { recordCompletion() }
            advance()
        }
    }

    private func advance() {
        let next: Phase
        switch phase {
        case .focus: next = completedToday % 4 == 0 && completedToday > 0 ? .longBreak : .shortBreak
        case .shortBreak, .longBreak: next = .focus
        }
        select(next)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
    }

    private func recordCompletion() {
        completedToday = Self.savedCount(defaults) + 1
        defaults.set(Self.dayKey(), forKey: "pomodoroDay")
        defaults.set(completedToday, forKey: "pomodoroCount")
    }

    private static func dayKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
