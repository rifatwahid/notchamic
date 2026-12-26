import AppKit
import Combine
import SwiftUI

/// The notch hub: a black panel that grows out of the notch when the pointer rests on it.
@MainActor
final class NotchHubController {
    private unowned let manager: MenuBarManager
    let state: NotchState
    let models = HubModels()

    private var panel: NotchPanel?
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    /// Opened by click or hotkey: stays until dismissed instead of following the pointer.
    private var isSticky = false
    /// After closing, the pointer must leave the notch once before hovering can reopen it,
    /// otherwise a pointer resting on the notch would reopen the hub in a loop.
    private var isArmed = true
    private var pointerTimer: Timer?
    private var hoverTicks = 0
    private var outsideSince: Date?

    private let settings = Settings.shared
    private lazy var layout = HubLayout(models: models)
    private lazy var deviceAlerts = DeviceAlerts(alerts: models.alerts)
    private lazy var claudeActivity = ClaudeActivity(alerts: models.alerts)

    init(manager: MenuBarManager) {
        self.manager = manager
        self.state = NotchState(geometry: NotchGeometry(screen: NotchGeometry.preferredScreen()))
    }

    func start() {
        let view = NotchHubView(
            state: state,
            alerts: models.alerts,
            layout: layout,
            models: models,
            onDragEntered: { [weak self] in self?.dragEntered() },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onClose: { [weak self] in self?.collapse() }
        )
        let hosting = HoverHostingView(rootView: view)
        // Without this the hosting view forces the window to at least the size of the
        // expanded content, so the closed hub would cover part of the menu bar.
        hosting.sizingOptions = []

        let panel = NotchPanel(contentView: hosting)
        self.panel = panel
        // The panel always has the expanded size, so the SwiftUI layout never changes size
        // and the shape grows straight out of the notch. While closed it ignores the mouse,
        // so clicks go through to the menu bar underneath.
        panel.setFrame(state.geometry.expandedFrame, display: true)
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        startPointerTimer()
        deviceAlerts.start()
        claudeActivity.update()
        NotificationCenter.default.addObserver(
            forName: .notchamicAlertSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deviceAlerts.updateBluetooth()
                self?.claudeActivity.update()
            }
        }
        DebugLog.write("start panel frame=\(panel.frame) screen=\(state.geometry.screen.frame) hasNotch=\(state.geometry.hasNotch) notch=\(state.geometry.notchSize)")

        if DebugLog.enabled {
            let center = DistributedNotificationCenter.default()
            center.addObserver(forName: Notification.Name("notchamic.debug.expand"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.expand(sticky: true) }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.collapse"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.collapse() }
            }
            for page in NotchPage.allCases {
                center.addObserver(forName: Notification.Name("notchamic.debug.page.\(page.rawValue)"), object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.state.page = page }
                }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.tabs"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.models.music.debugDumpTabs() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.playpause"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.models.music.playPause() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.alert"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.models.alerts.post(IslandAlert(symbol: "bolt.fill", tint: .green, title: "Charger connected", detail: "Battery at 80%"))
                }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.back10"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.models.music.skip(by: -10) }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.hiding"), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Settings.shared.iconHiding.toggle() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.icon"), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Settings.shared.menuBarIcon.toggle() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.tray"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.manager.dropdown.toggle() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.trayclick"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.manager.dropdown.activateFirst() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.hide"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.manager.toggleExpandedInPlace() }
            }
            center.addObserver(forName: Notification.Name("notchamic.debug.snapshot"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.writeSnapshot() }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }

        state.$page
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.pageChanged() }
            }
            .store(in: &cancellables)
    }

    var isExpanded: Bool { state.isExpanded }

    // MARK: Pointer handling

    /// The pointer is polled instead of relying on tracking-area events: those never
    /// arrive for a panel sitting over the notch, and they also fire spuriously while the
    /// window resizes. Ten checks per second cost next to nothing.
    private func startPointerTimer() {
        pointerTimer?.invalidate()
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerTick() }
        }
    }

    private func pointerTick() {
        let mouse = NSEvent.mouseLocation
        if state.isExpanded {
            watchPointer(mouse: mouse)
            return
        }
        if models.alerts.current != nil {
            // The panel is much larger than an alert, so it only takes the mouse on the alert.
            let onAlert = state.geometry.alertFrame.contains(mouse)
            models.alerts.isHeld = onAlert
            panel?.ignoresMouseEvents = !onAlert
            // A pointer left on the notch afterwards must not open the dashboard.
            hoverTicks = 0
            isArmed = false
            return
        }
        if panel?.ignoresMouseEvents == false { panel?.ignoresMouseEvents = true }

        // The pointer rests on the notch (a little slack all around, and above the screen
        // edge because the pointer stops at the top pixel row).
        let zone = state.geometry.collapsedFrame.insetBy(dx: -4, dy: -4).union(
            NSRect(x: state.geometry.collapsedFrame.minX, y: state.geometry.screen.frame.maxY, width: state.geometry.collapsedFrame.width, height: 8)
        )
        if zone.contains(mouse) {
            hoverTicks += 1
            if hoverTicks == 2, settings.hoverEnabled, isArmed {
                DebugLog.write("hover dwell -> expand mouse=\(mouse)")
                expand()
            }
        } else {
            hoverTicks = 0
            isArmed = true
        }
    }

    /// The visible black shape in screen coordinates, with a little slack.
    private var hubRect: NSRect {
        let frame = state.geometry.screen.frame
        let size = CGSize(width: layout.width(for: state.page, geometry: state.geometry), height: NotchGeometry.contentSize.height)
        let height = size.height + state.geometry.topInset
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - height, width: size.width, height: height + 60)
            .insetBy(dx: -10, dy: 0)
            .offsetBy(dx: 0, dy: -10)
    }

    private func startWatchingPointer() {
        outsideSince = nil
    }

    private func stopWatchingPointer() {
        outsideSince = nil
    }

    private func watchPointer(mouse: NSPoint) {
        let inside = hubRect.contains(mouse)
        // Keep the hub open while the user is typing in a field (search, notes).
        let isTyping = panel?.firstResponder is NSTextView
        if inside || isSticky || isTyping {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > 0.3 { collapse() }
        } else {
            outsideSince = Date()
        }
    }

    private func dragEntered() {
        guard !state.isExpanded else { return }
        expand(page: .files)
    }

    // MARK: Expand / collapse

    /// Toggle used by the menu bar icon and the hotkey.
    func togglePinned(page: NotchPage = .home) {
        if state.isExpanded {
            collapse()
        } else {
            expand(page: page, sticky: true)
        }
    }

    func expand(page: NotchPage? = nil, sticky: Bool = false) {
        guard let panel else { return }
        DebugLog.write("expand page=\(String(describing: page)) sticky=\(sticky) collapsedFrame=\(state.geometry.collapsedFrame) expandedFrame=\(state.geometry.expandedFrame)")
        expandWork?.cancel()
        collapseWork?.cancel()

        refreshGeometry()
        if let page { state.page = page }
        isSticky = sticky
        panel.setFrame(state.geometry.expandedFrame, display: true)
        panel.ignoresMouseEvents = false
        layout.setExpanded(true)
        state.isExpanded = true
        models.alerts.isBlocked = true
        startWatchingPointer()
        installMonitors()
        pageChanged()
    }

    func collapse() {
        guard state.isExpanded else { return }
        DebugLog.write("collapse mouse=\(NSEvent.mouseLocation)")
        expandWork?.cancel()
        collapseWork?.cancel()
        isSticky = false
        isArmed = false
        hoverTicks = 0
        state.isExpanded = false
        layout.setExpanded(false)
        models.alerts.isBlocked = false
        stopWatchingPointer()
        removeMonitors()
        models.music.setActive(false)
        models.focus.setMirrorActive(false)
        models.stats.setActive(false)
        models.ai.setActive(false)
        panel?.resignKey()
        panel?.ignoresMouseEvents = true
    }

    private func pageChanged() {
        guard state.isExpanded else { return }
        let page = state.page
        models.music.setActive(page == .home)
        models.focus.setMirrorActive(page == .mirror)
        models.stats.setActive(page == .tools)
        models.ai.setActive(page == .ai || page == .home)
        switch page {
        case .home:
            models.focus.calendar.reload()
            models.battery.refresh()
        case .ai:
            break
        case .tools:
            models.reminders.reload()
            models.actions.refresh()
        case .extras:
            models.devices.refresh()
            models.downloads.refresh()
        case .clipboard:
            models.clipboard.refreshNow()
        case .files, .mirror:
            break
        }
    }

    private func refreshGeometry() {
        let screen = NotchGeometry.preferredScreen()
        if screen != state.geometry.screen || state.geometry.hasNotch != NotchGeometry(screen: screen).hasNotch {
            state.geometry = NotchGeometry(screen: screen)
        }
    }

    private func screensChanged() {
        state.geometry = NotchGeometry(screen: NotchGeometry.preferredScreen())
        panel?.setFrame(state.geometry.expandedFrame, display: true)
    }

    /// Debug only: renders the hub's view hierarchy to a PNG.
    private func writeSnapshot() {
        guard let view = panel?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        // Outline the camera cutout, which a picture of the view cannot show.
        if state.geometry.hasNotch, SimulatedDisplay.current != nil, let context = NSGraphicsContext(bitmapImageRep: rep) {
            let size = state.geometry.notchSize
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            NSColor.systemRed.setStroke()
            NSBezierPath(rect: NSRect(
                x: view.bounds.midX - size.width / 2, y: view.bounds.height - state.geometry.topInset - size.height,
                width: size.width, height: size.height
            )).stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: "/tmp/notchamic-hub.png"))
        }
    }

    private func openSettings() {
        collapse()
        SettingsWindowController.shared.show()
    }

    // MARK: Dismissal

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.state.isExpanded, let panel = self.panel, !DebugLog.enabled else { return }
                if !panel.frame.contains(NSEvent.mouseLocation), !self.isOverToggle() {
                    self.collapse()
                }
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape
                self.collapse()
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    /// Clicks on the menu bar toggle are handled by the toggle itself.
    private func isOverToggle() -> Bool {
        guard let frame = manager.toggleButton?.window?.frame else { return false }
        return frame.contains(NSEvent.mouseLocation)
    }
}

/// Borderless panel above the menu bar. It can take keyboard focus (for the clipboard
/// search) without activating Notchamic or stealing focus from the front app.
final class NotchPanel: NSPanel {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.contentView = contentView
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Receives tracking-area events. It is a separate object so the hosting view's own
/// (SwiftUI) tracking areas, which are owned by the hosting view, are left alone.
final class HoverTracker: NSObject {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?

    @objc func mouseEntered(with event: NSEvent) { onEnter?() }
    @objc func mouseExited(with event: NSEvent) { onExit?() }
}

/// Hosting view that reports the pointer entering and leaving the panel.
final class HoverHostingView<Content: View>: NSHostingView<Content> {
    let tracker = HoverTracker()

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === tracker }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: tracker,
            userInfo: nil
        ))
    }
}
