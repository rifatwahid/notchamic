import AppKit
import AVFoundation
import EventKit
import SwiftUI

/// Calendar, pomodoro timer and camera mirror models used by the dashboard.
@MainActor
final class FocusModel: ObservableObject {
    let calendar = CalendarStore()
    let pomodoro = PomodoroModel()
    let mirror = MirrorModel()

    func setMirrorActive(_ active: Bool) {
        mirror.setRunning(active)
    }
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
    private static func meetingLink(in fields: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "around.co", "gotomeeting.com", "bluejeans.com"]
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for field in fields {
            guard let field else { continue }
            let range = NSRange(field.startIndex..., in: field)
            for match in detector.matches(in: field, options: [], range: range) {
                if let url = match.url, let host = url.host, hosts.contains(where: { host.hasSuffix($0) }) {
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
                    id: $0.eventIdentifier ?? UUID().uuidString,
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
        var minutes: Int {
            switch self {
            case .focus: return 25
            case .shortBreak: return 5
            case .longBreak: return 15
            }
        }
    }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var isRunning = false
    @Published private(set) var completedToday: Int

    private var endDate: Date?
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        let today = Self.dayKey()
        completedToday = defaults.string(forKey: "pomodoroDay") == today ? defaults.integer(forKey: "pomodoroCount") : 0
    }

    /// Nobody is using the timer: a fresh focus round that has not been started.
    var isIdle: Bool { phase == .focus && !isRunning && remaining == TimeInterval(phase.minutes * 60) }

    var progress: Double {
        1 - remaining / Double(phase.minutes * 60)
    }

    func select(_ phase: Phase) {
        stopTimer()
        self.phase = phase
        remaining = TimeInterval(phase.minutes * 60)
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
        completedToday += 1
        defaults.set(Self.dayKey(), forKey: "pomodoroDay")
        defaults.set(completedToday, forKey: "pomodoroCount")
    }

    private static func dayKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

// MARK: Mirror

@MainActor
final class MirrorModel: ObservableObject {
    @Published private(set) var authorization = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var hasCamera = true

    nonisolated let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "notchamic.mirror")
    private var configured = false

    func setRunning(_ running: Bool) {
        authorization = AVCaptureDevice.authorizationStatus(for: .video)
        guard running else {
            stop()
            return
        }
        switch authorization {
        case .authorized:
            start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.authorization = AVCaptureDevice.authorizationStatus(for: .video)
                    if granted { self.start() }
                }
            }
        default:
            break
        }
    }

    private func start() {
        if !configured {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                hasCamera = false
                return
            }
            session.beginConfiguration()
            session.sessionPreset = .medium
            if session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
            configured = true
        }
        let session = self.session
        queue.async {
            if !session.isRunning { session.startRunning() }
        }
    }

    private func stop() {
        let session = self.session
        queue.async {
            if session.isRunning { session.stopRunning() }
        }
    }
}
