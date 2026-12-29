import SwiftUI
import UniformTypeIdentifiers

/// Black shape for the hub. Under a notch it is square at the top (it merges with the notch
/// and the screen edge); around the Dynamic Island it floats, so every corner is rounded.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let limit = min(rect.height, rect.width) / 2
        let top = max(0, min(topRadius, limit))
        let bottom = max(0, min(bottomRadius, limit))
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom,
            bottomTrailingRadius: bottom, topTrailingRadius: top,
            style: .circular
        ).path(in: rect)
    }
}

struct NotchHubView: View {
    @ObservedObject var state: NotchState
    @ObservedObject var alerts: AlertCenter
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject var layout: HubLayout
    @ObservedObject private var settings = Settings.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let models: HubModels
    let onDragEntered: () -> Void
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    private var geometry: NotchGeometry { state.geometry }
    private var size: CGSize {
        if state.isExpanded { return expandedSize }
        return alerts.current == nil ? geometry.notchSize : geometry.alertSize
    }

    private var expandedSize: CGSize {
        CGSize(width: layout.width(for: state.page, geometry: geometry), height: NotchGeometry.contentSize.height)
    }

    /// The black shape is out, as the dashboard or as an alert.
    private var isOut: Bool { state.isExpanded || alerts.current != nil }

    private let spring = Animation.spring(response: 0.42, dampingFraction: 0.8)

    var body: some View {
        ZStack(alignment: .top) {
            shape
            if let alert = alerts.current, !state.isExpanded {
                IslandAlertView(alert: alert, onTap: { alerts.activate() })
                    .padding(.top, geometry.alertTopSpace)
                    .transition(.opacity.animation(.easeOut(duration: 0.15).delay(0.08)))
            }
            // Cut off at the shape, which is still growing or already shrinking while the cards fade.
            ZStack(alignment: .top) {
                if state.isExpanded {
                    expandedContent
                        .frame(width: expandedSize.width, height: expandedSize.height, alignment: .top)
                        .animation(spring, value: expandedSize)
                        .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.1)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(outline)
            .animation(spring, value: size)
        }
        .padding(.top, geometry.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onDrop(
            of: [UTType.fileURL, UTType.url],
            isTargeted: Binding(get: { false }, set: { targeted in if targeted { onDragEntered() } })
        ) { providers in
            models.files.add(providers: providers)
            return true
        }
        .animation(spring, value: state.isExpanded)
        .animation(spring, value: alerts.current?.id)
    }

    /// How much of the desktop shows through. Closed, the shape has to look like the notch itself.
    private var clearness: Double { isOut && !reduceTransparency ? settings.transparency : 0 }

    private var outline: NotchShape {
        NotchShape(topRadius: geometry.hasIsland ? bottomRadius : 0, bottomRadius: bottomRadius)
    }

    private var shape: some View {
        ZStack {
            // The shadow only falls around the shape. Below it, it would show through the glass.
            outline.fill(Color.black)
                .shadow(color: .black.opacity(isOut ? 0.45 : 0), radius: 18, x: 0, y: 8)
                .mask {
                    ZStack {
                        Rectangle().padding(-NotchGeometry.margin * 2)
                        outline.blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            // Always there, so that it grows together with the shape.
            VisualEffectBackground().clipShape(outline).opacity(clearness > 0 ? 1 : 0)
            outline.fill(Color.black.opacity(1 - clearness))
            // Glass needs an edge to stand out from a dark window behind it.
            outline.stroke(Color.white.opacity(0.14 * clearness), lineWidth: 1)
        }
            .frame(width: size.width, height: size.height)
            .animation(spring, value: size)
            .opacity(isOut ? 1 : closedOpacity)
            .animation(fade, value: isOut)
    }

    private var bottomRadius: CGFloat {
        if state.isExpanded { return 30 }
        if alerts.current != nil { return 24 }
        if geometry.hasIsland { return geometry.notchSize.height / 2 }
        return geometry.hasNotch ? 10 : 3
    }

    /// With a notch the closed shape is exactly the notch, so it disappears into the
    /// hardware. The island belongs to macOS, which draws its own content around it, so
    /// nothing is drawn there. On other displays the closed state is a faint pill.
    private var closedOpacity: Double {
        if geometry.hasIsland { return 0 }
        return geometry.hasNotch ? 1 : 0.35
    }

    /// Around the island the shape appears at once and only fades after shrinking back.
    private var fade: Animation {
        guard geometry.hasIsland else { return spring }
        return isOut ? .easeOut(duration: 0.06) : .easeIn(duration: 0.12).delay(0.26)
    }

    // MARK: Expanded

    private var expandedContent: some View {
        VStack(spacing: 0) {
            header
            pageContent
                .padding(.horizontal, HubLayout.padding)
                .padding(.top, 4)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        let pages = NotchPage.allCases
        return HStack(spacing: 0) {
            // Next to the camera, so they stay under the pointer when a page has another width.
            HStack(spacing: 4) {
                ForEach(pages) { page in pageButton(page) }
            }
            .frame(width: NotchGeometry.tabsWidth)
            .padding(.trailing, geometry.headerGap)
            .frame(width: expandedSize.width / 2, alignment: .trailing)

            Spacer(minLength: 0)

            // With the Update button there may be too little room next to the camera for the percentage.
            ViewThatFits(in: .horizontal) {
                headerEnd(showsPercent: true)
                headerEnd(showsPercent: false)
            }
            .frame(width: expandedSize.width / 2 - geometry.headerGap - 26, alignment: .trailing)
            .padding(.trailing, 26)
        }
        .frame(height: geometry.headerHeight)
    }

    private func headerEnd(showsPercent: Bool) -> some View {
        HStack(spacing: 10) {
            if let version = updates.available { updateButton(version) }
            BatteryBadge(battery: models.battery, showsPercent: showsPercent)
            iconButton("gearshape", help: "Notchamic settings", action: onOpenSettings)
            iconButton("xmark", help: "Close", action: onClose)
        }
    }

    /// Stays on every page until the new version is installed or skipped.
    private func updateButton(_ version: String) -> some View {
        Button {
            onClose()
            updates.openUpdater()
        } label: {
            Text("Update")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 9)
                .frame(height: 20)
                .background(Capsule().fill(Color.brand))
        }
        .buttonStyle(.plain)
        .help("Notchamic \(version) is available. Click to see what's new and update.")
        .accessibilityLabel("Update to Notchamic \(version)")
    }

    private func pageButton(_ page: NotchPage) -> some View {
        let selected = state.page == page
        return Button {
            state.page = page
        } label: {
            Image(systemName: page.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.5))
                .frame(width: 34, height: 26)
                .background(Capsule().fill(Color.white.opacity(selected ? 0.18 : 0)))
        }
        .buttonStyle(.plain)
        .help(page.title)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var pageContent: some View {
        switch state.page {
        case .home:
            DashboardView(
                music: models.music,
                calendar: models.focus.calendar,
                notes: models.notes,
                pomodoro: models.focus.pomodoro,
                ai: models.ai,
                layout: layout,
                onOpenAI: { state.page = .ai }
            )
        case .ai:
            AIView(store: models.ai, layout: layout)
        case .tools:
            ToolsView(
                stats: models.stats,
                actions: models.actions,
                reminders: models.reminders,
                clocks: models.clocks,
                devices: models.devices,
                layout: layout,
                onDismiss: onClose
            )
        case .clipboard:
            CardRow {
                ClipboardTab(store: models.clipboard).card(.clipboard)
                if layout.shows(.downloads, on: .clipboard) { DownloadsCard(store: models.downloads).card(.downloads) }
            }
        case .files:
            FilesTab(store: models.files)
        }
    }
}

private struct BatteryBadge: View {
    @ObservedObject var battery: BatteryMonitor
    let showsPercent: Bool

    var body: some View {
        if let percent = battery.percent {
            HStack(spacing: 4) {
                if showsPercent {
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                }
                Image(systemName: battery.isCharging ? "battery.100percent.bolt" : symbol(for: percent))
                    .font(.system(size: 13))
                    .foregroundStyle(battery.isCharging ? Color.green : (percent <= 20 ? Color.red : Color.white))
            }
            .foregroundStyle(Color.white.opacity(0.8))
            .help("Battery at \(percent)%")
        }
    }

    private func symbol(for percent: Int) -> String {
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
