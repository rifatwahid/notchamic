import Combine
import SwiftUI

/// A card of the hub. `width` is its share of the row, in points when nothing is stretched.
enum HubCard: String {
    case music, agenda, ai, note, timer, start
    case claude, codex, models
    case stats, actions, reminders, clocks, devices
    case clipboard, downloads

    var width: CGFloat {
        switch self {
        case .music: return 232
        case .agenda: return 172
        case .ai: return 196
        case .note: return 180
        case .timer: return 140
        case .start: return 150
        case .claude: return 280
        case .codex: return 236
        case .models: return 190
        case .stats: return 180
        case .actions: return 220
        case .reminders: return 210
        case .clocks: return 126
        case .devices: return 150
        case .clipboard: return 350
        case .downloads: return 240
        }
    }

    /// The dashboard's cards that Settings can turn off.
    static let optional: [(card: HubCard, title: String)] = [
        (.music, "Music"), (.agenda, "Next meeting"), (.ai, "AI usage"), (.note, "Quick note"), (.timer, "Focus timer"),
    ]
}

/// Decides which cards have something to show, and how wide the hub is with them.
@MainActor
final class HubLayout: ObservableObject {
    nonisolated static let spacing: CGFloat = 10
    nonisolated static let padding: CGFloat = 22

    @Published private(set) var cards: [NotchPage: [HubCard]] = [:]
    /// The note was opened by hand, so it stays although it is still empty.
    private var isNoteOpen = false
    private var isAddingReminder = false
    private var isExpanded = false

    private let models: HubModels
    private let settings = Settings.shared
    private var changes: AnyCancellable?
    /// A card that just ran empty stays for a moment: between two songs there is no title.
    private var emptySince: [HubCard: Date] = [:]
    private static let patience: TimeInterval = 2

    init(models: HubModels) {
        self.models = models
        let sources: [ObservableObjectPublisher] = [
            models.music.objectWillChange, models.focus.calendar.objectWillChange, models.focus.pomodoro.objectWillChange,
            models.notes.objectWillChange, models.ai.objectWillChange, models.reminders.objectWillChange,
            models.clipboard.objectWillChange, models.devices.objectWillChange, models.downloads.objectWillChange,
            settings.objectWillChange,
        ]
        // The publishers fire before the change, the main queue runs this after it.
        changes = Publishers.MergeMany(sources)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        update()
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        if !expanded {
            isNoteOpen = false
            isAddingReminder = false
        }
        emptySince = [:]
        update()
    }

    func openNote() {
        isNoteOpen = true
        update()
    }

    func openReminders() {
        isAddingReminder = true
        models.reminders.allowAccess()
        update()
    }

    func shows(_ card: HubCard, on page: NotchPage) -> Bool { cards[page]?.contains(card) == true }

    /// Width of the hub. All pages are as wide as the dashboard, so it stays put when the page changes.
    /// Only a page whose cards need more room is wider.
    func width(for page: NotchPage, geometry: NotchGeometry) -> CGFloat {
        let header = 2 * (geometry.headerGap + NotchGeometry.tabsWidth + Self.padding)
        let needed = max(row(cards[page] ?? []), row(cards[.home] ?? []), header, Self.normalWidth)
        return min(needed, NotchGeometry.contentSize.width)
    }

    private static let normalWidth: CGFloat = 644

    private func row(_ cards: [HubCard]) -> CGFloat {
        cards.reduce(0) { $0 + $1.width } + CGFloat(max(cards.count - 1, 0)) * Self.spacing + Self.padding * 2
    }

    // MARK: What has something to show

    private func update() {
        var new: [NotchPage: [HubCard]] = [
            .home: homeCards(),
            .ai: [.claude] + (models.ai.hasCodexData ? [.codex] : []) + (models.ai.claude?.models.isEmpty == false ? [.models] : []),
            .tools: [.stats, .actions] + (models.reminders.status == .ready && (isAddingReminder || !models.reminders.items.isEmpty) ? [.reminders] : []) + [.clocks]
                + (models.devices.devices.isEmpty ? [] : [.devices]),
            .clipboard: [.clipboard] + (models.downloads.items.isEmpty && settings.recentDownloads ? [] : [.downloads]),
        ]
        if isExpanded { new[.home] = keepingRecentlyEmptied(new[.home] ?? []) }
        if new != cards { cards = new }
    }

    private func homeCards() -> [HubCard] {
        func isOn(_ card: HubCard) -> Bool { !settings.hiddenCards.contains(card.rawValue) }
        let music = models.music, calendar = models.focus.calendar
        var cards: [HubCard] = []
        if isOn(.music), !music.title.isEmpty || music.automationDenied || music.hint != nil || music.needsAccess != nil { cards.append(.music) }
        if isOn(.agenda), calendar.status == .ready, calendar.nextEvent != nil { cards.append(.agenda) }
        if isOn(.ai), models.ai.hasSummary { cards.append(.ai) }

        // An empty note and an idle timer have nothing to show, but they must stay within reach.
        if isOn(.note), !models.notes.text.isEmpty { isNoteOpen = isNoteOpen || isExpanded }
        let hasNote = isOn(.note) && (isNoteOpen || !models.notes.text.isEmpty)
        let hasTimer = isOn(.timer) && !models.focus.pomodoro.isIdle
        if hasNote { cards.append(.note) }
        if hasTimer { cards.append(.timer) }
        if (isOn(.note) && !hasNote) || (isOn(.timer) && !hasTimer) { cards.append(.start) }
        return cards
    }

    /// Also before the access is allowed: the click asks for it.
    var offersReminder: Bool { !shows(.reminders, on: .tools) }
    var offersNote: Bool { !settings.hiddenCards.contains(HubCard.note.rawValue) && !shows(.note, on: .home) }
    var offersTimer: Bool { !settings.hiddenCards.contains(HubCard.timer.rawValue) && !shows(.timer, on: .home) }

    private func keepingRecentlyEmptied(_ new: [HubCard]) -> [HubCard] {
        let now = Date(), order: [HubCard] = [.music, .agenda, .ai, .note, .timer, .start]
        var kept = Set(new)
        for card in [HubCard.music, .agenda, .ai] {
            guard !new.contains(card), !settings.hiddenCards.contains(card.rawValue), shows(card, on: .home) else {
                emptySince[card] = nil
                continue
            }
            let since = emptySince[card] ?? now
            if emptySince[card] == nil {
                emptySince[card] = now
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience + 0.05) { [weak self] in self?.update() }
            }
            if now.timeIntervalSince(since) < Self.patience { kept.insert(card) }
        }
        return order.filter(kept.contains)
    }
}

/// Lays cards out in a row that is always filled, each as wide as its share.
struct CardRow: Layout {
    private struct Share: LayoutValueKey { static let defaultValue: CGFloat = 100 }

    static func share(_ view: some View, _ width: CGFloat) -> some View { view.layoutValue(key: Share.self, value: width) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 900, height: 172))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let free = bounds.width - HubLayout.spacing * CGFloat(subviews.count - 1)
        let total = subviews.reduce(0) { $0 + $1[Share.self] }
        var x = bounds.minX
        for view in subviews {
            let width = free * view[Share.self] / total
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + HubLayout.spacing
        }
    }
}

extension View {
    func card(_ card: HubCard) -> some View { CardRow.share(self, card.width).transition(.opacity) }
}
