import EventKit
import SwiftUI
import Foundation

@MainActor
final class RemindersStore: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
        /// Due before now, or before today if it has no time.
        let isOverdue: Bool
        fileprivate let reminder: SendableReminder
    }

    /// EventKit objects are not Sendable; they are only touched on the main actor.
    fileprivate final class SendableReminder: @unchecked Sendable {
        let value: EKReminder
        init(_ value: EKReminder) { self.value = value }
    }

    enum Status { case unknown, denied, ready }

    @Published private(set) var items: [Item] = []
    @Published private(set) var status: Status = .unknown
    @Published var newTitle = ""
    /// Titles being changed, by reminder.
    @Published private var drafts: [String: String] = [:]

    private let store = EKEventStore()

    /// Never asks for access by itself, see `allowAccess`.
    func reload() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            // What was asked before the access was given stays empty otherwise.
            if status != .ready { store.reset() }
            status = .ready
            fetch()
        case .notDetermined:
            status = .unknown
        default:
            status = .denied
        }
    }

    /// Asks for access, or shows where to allow it after a no.
    func allowAccess() {
        guard status != .ready else { return }
        Task { [weak self] in
            await Permissions.allow(.reminder)
            self?.reload()
        }
    }

    private func fetch() {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let wrapped = (reminders ?? []).map { SendableReminder($0) }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.items = wrapped
                    .map { Item(id: $0.value.calendarItemIdentifier, title: $0.value.title ?? "Untitled",
                                due: $0.value.dueDateComponents?.date, isOverdue: Self.isOverdue($0.value.dueDateComponents), reminder: $0) }
                    .sorted { lhs, rhs in
                        switch (lhs.due, rhs.due) {
                        case let (a?, b?): return a < b
                        case (_?, nil): return true
                        case (nil, _?): return false
                        default: return lhs.title < rhs.title
                        }
                    }
            }
        }
    }

    func title(of item: Item) -> Binding<String> {
        Binding(get: { [weak self] in self?.drafts[item.id] ?? item.title }, set: { [weak self] in self?.drafts[item.id] = $0 })
    }

    /// Saves every title that was changed. Called when a field is left, and when the hub closes.
    func saveTitles() {
        guard !drafts.isEmpty else { return }
        for item in items {
            guard let title = drafts[item.id]?.trimmingCharacters(in: .whitespaces), !title.isEmpty, title != item.title else { continue }
            item.reminder.value.title = title
            try? store.save(item.reminder.value, commit: true)
        }
        // What could not be saved shows its old title again.
        drafts = [:]
        fetch()
    }

    func complete(_ item: Item) {
        item.reminder.value.isCompleted = true
        guard (try? store.save(item.reminder.value, commit: true)) != nil else {
            item.reminder.value.isCompleted = false
            return
        }
        items.removeAll { $0.id == item.id }
    }

    private static func isOverdue(_ due: DateComponents?) -> Bool {
        guard let due, let date = due.date else { return false }
        return due.hour == nil ? date < Calendar.current.startOfDay(for: Date()) : date < Date()
    }

    func add() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let calendar = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        guard (try? store.save(reminder, commit: true)) != nil else { return }
        newTitle = ""
        fetch()
    }
}
