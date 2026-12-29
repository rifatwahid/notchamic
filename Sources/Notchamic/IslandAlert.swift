import SwiftUI

/// A short message that drops out of the notch or island and leaves by itself.
struct IslandAlert: Identifiable {
    let id = UUID()
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    /// Runs when the alert is clicked.
    var action: (@MainActor () -> Void)?
    /// Seconds until it leaves.
    var visibleTime: TimeInterval = 4.5
    /// Runs when it appears. It may never do so, see `AlertCenter`.
    var onShow: (@MainActor () -> Void)?
}

/// Shows alerts one after another. While the dashboard is open they wait, and are dropped
/// once they are too old to matter.
@MainActor
final class AlertCenter: ObservableObject {
    nonisolated static let size = CGSize(width: 340, height: 50)
    private static let staleAfter: TimeInterval = 20

    @Published private(set) var current: IslandAlert?
    /// The pointer rests on the alert, so it stays.
    var isHeld = false
    /// No alert may appear now, because the dashboard is open.
    var isBlocked = false {
        didSet { if isBlocked { dismiss() } else { showNext() } }
    }

    private var waiting: [(alert: IslandAlert, posted: Date)] = []
    private var shownAt = Date.distantPast
    private var timer: Timer?

    func post(_ alert: IslandAlert) {
        DebugLog.write("alert posted: \(alert.title) | \(alert.detail)")
        waiting.append((alert, Date()))
        if waiting.count > 5 { waiting.removeFirst() }
        showNext()
    }

    func activate() {
        let action = current?.action
        dismiss()
        action?()
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        isHeld = false
        current = nil
    }

    private func showNext() {
        guard current == nil, !isBlocked, timer == nil else { return }
        waiting.removeAll { Date().timeIntervalSince($0.posted) > Self.staleAfter }
        guard !waiting.isEmpty else { return }
        let alert = waiting.removeFirst().alert
        current = alert
        shownAt = Date()
        alert.onShow?()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let visibleTime = current?.visibleTime ?? 0
        if isHeld { shownAt = max(shownAt, Date().addingTimeInterval(-visibleTime + 1.5)) }
        guard Date().timeIntervalSince(shownAt) > visibleTime else { return }
        dismiss()
        guard !waiting.isEmpty else { return }
        // Let the shape fold back before the next one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showNext() }
    }
}

struct IslandAlertView: View {
    let alert: IslandAlert
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: alert.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(alert.tint)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(alert.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(alert.detail).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.6))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if alert.action != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(width: AlertCenter.size.width, height: AlertCenter.size.height)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .combine)
    }
}
