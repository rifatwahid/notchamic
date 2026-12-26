import EventKit
import SwiftUI
import Foundation

@MainActor
final class RemindersStore: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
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

    func reload() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            status = .ready
            fetch()
        case .notDetermined:
            Task { [weak self] in
                let granted = (try? await self?.store.requestFullAccessToReminders()) ?? false
                guard let self else { return }
                self.status = granted ? .ready : .denied
                if granted { self.fetch() }
            }
        default:
            status = .denied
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
                                due: $0.value.dueDateComponents?.date, reminder: $0) }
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

    func saveTitle(of item: Item) {
        guard let title = drafts.removeValue(forKey: item.id)?.trimmingCharacters(in: .whitespaces), !title.isEmpty, title != item.title else { return }
        item.reminder.value.title = title
        try? store.save(item.reminder.value, commit: true)
        fetch()
    }

    func complete(_ item: Item) {
        item.reminder.value.isCompleted = true
        try? store.save(item.reminder.value, commit: true)
        items.removeAll { $0.id == item.id }
    }

    func add() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let calendar = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        try? store.save(reminder, commit: true)
        newTitle = ""
        fetch()
    }
}
