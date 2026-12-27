import AppKit
import Combine
import SwiftUI

/// The notch hub: a panel that grows out of the notch when the pointer rests on it.
@MainActor
final class NotchHubController {
    unowned let manager: MenuBarManager
    let state: NotchState
    let models = HubModels()

    private(set) var panel: NotchPanel?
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
    private var idleDragCount = 0
    /// The page whose data is being loaded, while the hub is open.
    private var activePage: NotchPage?

    private let settings = Settings.shared
    private lazy var layout = HubLayout(models: models)
    private lazy var deviceAlerts = DeviceAlerts(alerts: models.alerts)
    private lazy var claudeActivity = ClaudeActivity(alerts: models.alerts)

    init(manager: MenuBarManager) {
        self.manager = manager
        self.state = NotchState(geometry: NotchGeometry(screen: NotchGeometry.preferredScreen() ?? NSScreen()))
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
        let hosting = HubHostingView(rootView: view)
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
        UpdateChecker.shared.start(alerts: models.alerts)
        Statistics.shared.start()
        NotificationCenter.default.addObserver(
            forName: .notchamicAlertSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deviceAlerts.updateBluetooth()
                self?.claudeActivity.update()
            }
        }
        DebugLog.write("start panel frame=\(panel.frame) screen=\(state.geometry.screen.frame) hasNotch=\(state.geometry.hasNotch) notch=\(state.geometry.notchSize)")

        #if DEBUG_HOOKS
        installDebugHooks()
        #endif

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setAsleep(asleep) }
            }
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
        pointerTimer?.tolerance = 0.03
    }

    /// Nothing to watch while the display sleeps.
    private func setAsleep(_ asleep: Bool) {
        pointerTimer?.invalidate()
        if !asleep { startPointerTimer() }
        models.clipboard.setPolling(!asleep)
        claudeActivity.setPaused(asleep)
    }

    /// A file or link that is dragged onto the notch opens the file tray, also with hovering turned off.
    private func isDragging(_ mouse: NSPoint) -> Bool {
        let board = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 == 1 else {
            idleDragCount = board.changeCount
            return false
        }
        return board.changeCount != idleDragCount && state.geometry.collapsedFrame.insetBy(dx: -24, dy: -24).contains(mouse)
            && board.availableType(from: [.fileURL, .URL]) != nil
    }

    private func pointerTick() {
        let mouse = NSEvent.mouseLocation
        if state.isExpanded {
            watchPointer(mouse: mouse)
            return
        }
        if isDragging(mouse) {
            expand(page: .files)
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

    /// The visible shape in screen coordinates.
    private var hubFrame: NSRect {
        let frame = state.geometry.screen.frame
        let size = CGSize(width: layout.width(for: state.page, geometry: state.geometry), height: NotchGeometry.contentSize.height)
        let height = size.height + state.geometry.topInset
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - height, width: size.width, height: height)
    }

    private func watchPointer(mouse: NSPoint) {
        let frame = hubFrame
        // The panel is wider than the shape. Beside it, clicks belong to what is there. Not during a drag, though.
        if NSEvent.pressedMouseButtons == 0 { panel?.ignoresMouseEvents = !frame.contains(mouse) }

        // A little slack, and beyond the screen edge, where the pointer stops at the top pixel row.
        let inside = NSRect(x: frame.minX - 10, y: frame.minY - 10, width: frame.width + 20, height: frame.height + 70).contains(mouse)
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
        refreshGeometry()
        if let page { state.page = page }
        isSticky = sticky
        panel.setFrame(state.geometry.expandedFrame, display: true)
        panel.ignoresMouseEvents = false
        layout.setExpanded(true)
        state.isExpanded = true
        models.alerts.isBlocked = true
        models.battery.refresh()
        models.focus.pomodoro.refreshDay()
        // Opened with the keyboard, so the keyboard has to reach it, at least Escape.
        if sticky { panel.makeKey() }
        outsideSince = nil
        installMonitors()
        pageChanged()
    }

    func collapse() {
        guard state.isExpanded else { return }
        DebugLog.write("collapse mouse=\(NSEvent.mouseLocation)")
        isSticky = false
        isArmed = false
        hoverTicks = 0
        state.isExpanded = false
        layout.setExpanded(false)
        models.alerts.isBlocked = false
        outsideSince = nil
        removeMonitors()
        models.music.setActive(false)
        models.stats.setActive(false)
        models.ai.setActive(false)
        models.reminders.saveTitles()
        activePage = nil
        panel?.ignoresMouseEvents = true
        returnKeyboard()
    }

    /// After typing in the hub, the keyboard goes back to the app in front. Only taking the panel off the screen for a
    /// moment does that, so it waits until the shape is closed.
    private func returnKeyboard() {
        guard panel?.isKeyWindow == true else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, let panel = self.panel, !self.state.isExpanded, panel.isKeyWindow else { return }
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func pageChanged() {
        guard state.isExpanded, state.page != activePage else { return }
        let page = state.page
        activePage = page
        models.music.setActive(page == .home)
        models.stats.setActive(page == .tools)
        models.ai.setActive(page == .ai || page == .home)
        switch page {
        case .home:
            models.focus.calendar.reload()
        case .ai:
            break
        case .tools:
            models.reminders.reload()
            models.devices.refresh()
            models.actions.refresh()
        case .clipboard:
            models.clipboard.refreshNow()
            models.downloads.refresh()
        case .files:
            break
        }
    }

    private func refreshGeometry() {
        guard let screen = NotchGeometry.preferredScreen() else { return }
        if screen != state.geometry.screen || state.geometry.hasNotch != NotchGeometry(screen: screen).hasNotch {
            state.geometry = NotchGeometry(screen: screen)
        }
    }

    private func screensChanged() {
        // Without a display there is nothing to place. The next one brings another notification.
        guard let screen = NotchGeometry.preferredScreen() else { return }
        state.geometry = NotchGeometry(screen: screen)
        panel?.setFrame(state.geometry.expandedFrame, display: true)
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
                guard let self, self.state.isExpanded, !DebugLog.enabled else { return }
                if !self.hubFrame.contains(NSEvent.mouseLocation), !self.isOverToggle() {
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

/// The first click already counts, although the app is not active.
final class HubHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
