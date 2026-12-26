import AppKit
import SwiftUI

/// The dropdown under the menu bar icon. It lists only the hidden menu bar icons, like
/// the Windows "show hidden icons" tray. Everything else lives in the notch dashboard.
@MainActor
final class TrayDropdownController {
    private unowned let manager: MenuBarManager
    private let hidden: HiddenItemsController
    private var panel: TrayDropdownPanel?
    private var clickMonitor: Any?
    private var keyMonitor: Any?

    init(manager: MenuBarManager) {
        self.manager = manager
        self.hidden = HiddenItemsController(manager: manager)
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        manager.hub.collapse()
        let panel = ensurePanel()
        reposition()
        panel.orderFrontRegardless()
        manager.toggleButton?.highlight(true)
        installMonitors()
        hidden.refresh(on: screen)
    }

    func hide() {
        panel?.orderOut(nil)
        removeMonitors()
        manager.toggleButton?.highlight(false)
    }

    /// For checking a click without moving the pointer.
    func activateFirst() {
        if let first = hidden.model.items.first { activate(first, kind: .primary) }
    }

    func activate(_ tray: TrayItem, kind: ItemClicker.Kind) {
        hide()
        hidden.activate(tray, kind: kind)
    }

    private var screen: NSScreen {
        manager.toggleButton?.window?.screen ?? NotchGeometry.preferredScreen() ?? NSScreen()
    }

    // MARK: Panel

    private func ensurePanel() -> TrayDropdownPanel {
        if let panel { return panel }
        let view = TrayDropdownView(model: hidden.model, onActivate: { [weak self] tray, kind in
            self?.activate(tray, kind: kind)
        }, onResize: { [weak self] in
            DispatchQueue.main.async { self?.reposition() }
        })
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = TrayDropdownPanel(contentView: hosting)
        self.panel = panel
        return panel
    }

    /// Hangs the panel just below the menu bar, right-aligned to the menu bar icon.
    private func reposition() {
        guard let panel else { return }
        let size = TrayDropdownView.size(for: hidden.model)
        let screen = self.screen
        let anchor = manager.toggleButton?.window?.frame
        let right = min(anchor?.maxX ?? screen.frame.maxX, screen.frame.maxX) + 6
        let x = max(screen.frame.minX + 8, min(right - size.width, screen.frame.maxX - size.width - 8))
        let y = screen.visibleFrame.maxY - size.height - 6
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    // MARK: Dismissal

    private func installMonitors() {
        removeMonitors()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, let panel = self.panel, panel.isVisible else { return }
                let mouse = NSEvent.mouseLocation
                let overToggle = self.manager.toggleButton?.window?.frame.contains(mouse) ?? false
                if !panel.frame.contains(mouse), !overToggle { self.hide() }
            }
        }
        // The panel never takes the keyboard, so Escape goes to the app in front. Seeing it there needs Accessibility,
        // which hiding icons needs anyway.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            DispatchQueue.main.async { self?.hide() }
        }
    }

    private func removeMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        clickMonitor = nil
        keyMonitor = nil
    }
}

final class TrayDropdownPanel: NSPanel {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.contentView = contentView
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct TrayDropdownView: View {
    @ObservedObject var model: TrayModel
    let onActivate: (TrayItem, ItemClicker.Kind) -> Void
    let onResize: () -> Void

    private static let columns = 6
    private static let cell = CGSize(width: 46, height: 38)
    private static let spacing: CGFloat = 6
    private static let padding: CGFloat = 12

    /// Fixed sizes keep the panel layout predictable (no SwiftUI-driven window resizing).
    static func size(for model: TrayModel) -> CGSize {
        guard model.accessibilityGranted, !model.items.isEmpty else {
            return CGSize(width: 260, height: model.accessibilityGranted ? 92 : 128)
        }
        let columns = min(Self.columns, model.items.count)
        let rows = (model.items.count + Self.columns - 1) / Self.columns
        let width = CGFloat(columns) * cell.width + CGFloat(columns - 1) * spacing + padding * 2
        let height = CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing + padding * 2
        return CGSize(width: max(width, 150), height: height)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Self.padding)
            .background(
                ZStack {
                    VisualEffectBackground()
                    Color.black.opacity(0.35)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
            )
            .environment(\.colorScheme, .dark)
            .onChange(of: model.items.count) { _ in onResize() }
            .onChange(of: model.accessibilityGranted) { _ in onResize() }
    }

    @ViewBuilder
    private var content: some View {
        if !model.accessibilityGranted {
            VStack(spacing: 8) {
                Text("Accessibility access needed").font(.system(size: 13, weight: .semibold))
                Text("Notchamic needs it to find and click your menu bar icons.")
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Grant Access") {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
            }
        } else if model.items.isEmpty {
            if model.isLoading {
                ProgressView().controlSize(.small)
            } else {
                VStack(spacing: 4) {
                    Text("Nothing hidden").font(.system(size: 13, weight: .semibold))
                    Text("⌘-drag icons to the left of the ┃ divider.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(Self.cell.width), spacing: Self.spacing), count: min(Self.columns, model.items.count)),
                spacing: Self.spacing
            ) {
                ForEach(model.items) { tray in
                    TrayCell(tray: tray, onActivate: onActivate)
                }
            }
        }
    }
}

// @State is a macro and the Command Line Tools toolchain ships without the SwiftUI
// macro plugin, so hover state lives in a tiny observable object instead.
private final class HoverState: ObservableObject {
    @Published var isHovering = false
}

private struct TrayCell: View {
    let tray: TrayItem
    let onActivate: (TrayItem, ItemClicker.Kind) -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(hover.isHovering ? 0.18 : 0.07))
            icon
        }
        .frame(width: 46, height: 38)
        .overlay(
            ClickCatcher(
                onPrimary: { onActivate(tray, .primary) },
                onSecondary: { onActivate(tray, .secondary) },
                onHover: { hover.isHovering = $0 }
            )
        )
        .help(tray.item.displayName)
    }

    @ViewBuilder
    private var icon: some View {
        if let image = tray.image {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(maxWidth: 34, maxHeight: 28)
        } else if let icon = tray.appIcon {
            Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 24, height: 24)
        } else {
            Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary)
        }
    }
}

/// Reports left click, right click and hover over a cell.
private struct ClickCatcher: NSViewRepresentable {
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.update(self)
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.update(self)
    }

    final class CatcherView: NSView {
        private var onPrimary: () -> Void = {}
        private var onSecondary: () -> Void = {}
        private var onHover: (Bool) -> Void = { _ in }

        func update(_ catcher: ClickCatcher) {
            onPrimary = catcher.onPrimary
            onSecondary = catcher.onSecondary
            onHover = catcher.onHover
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseUp(with event: NSEvent) { onPrimary() }
        override func rightMouseUp(with event: NSEvent) { onSecondary() }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self
            ))
        }

        override func mouseEntered(with event: NSEvent) { onHover(true) }
        override func mouseExited(with event: NSEvent) { onHover(false) }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
