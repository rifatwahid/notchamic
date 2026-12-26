import AppKit
import Combine

/// Owns Notchamic's two status items and the collapse/expand behaviour.
///
///     [ other apps ] [ hidden items ] ┃ [ visible items ] ⌄  [ system ]
///                                     ▲                    ▲
///                               divider (separator)     toggle
///
/// Collapsing makes the divider so wide that everything to its left disappears: up to macOS 26 it is
/// pushed off the edge of the screen, from macOS 27 on the menu bar leaves it out. The tray dropdown
/// then lists those items and forwards clicks to the real ones.
@MainActor
final class MenuBarManager: NSObject {
    private static let collapsedLength: CGFloat = 10_000

    private let toggleItem: NSStatusItem
    private let dividerItem: NSStatusItem
    private let settings = Settings.shared
    private let menu = NSMenu()

    private(set) var isCollapsed = false
    /// True while the bar was opened only to let a click through to a hidden item.
    private var isTemporarilyRevealed = false
    private var collapseTimer: Timer?
    private var mouseMonitor: Any?
    private var dragMonitor: Any?
    private var hidingChange: AnyCancellable?
    private var collapseTask: Task<Void, Never>?

    lazy var hub = NotchHubController(manager: self)
    lazy var dropdown = TrayDropdownController(manager: self)

    override init() {
        Self.seedPreferredPositions()
        toggleItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        dividerItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        toggleItem.autosaveName = "notchamic.toggle"
        dividerItem.autosaveName = "notchamic.divider"
        configureItems()
        showItems()
    }

    private func showItems() {
        // A hidden item forgets its place, and the divider has to be left of the icon.
        Self.seedPreferredPositions()
        toggleItem.isVisible = settings.showsMenuBarIcon
        dividerItem.isVisible = settings.iconHiding
    }

    /// Without hiding there is no divider, and nothing may stay folded away.
    private func applyHidingSetting() {
        dropdown.hide()
        setCollapsed(false)
        showItems()
        rebuildMenu()
        guard settings.iconHiding else { return }
        // The items need a moment to find their place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.setCollapsed(true) }
    }

    func start() {
        hub.start()
        watchForDraggedIcons()
        hidingChange = settings.$iconHiding.combineLatest(settings.$menuBarIcon)
            .removeDuplicates { $0 == $1 }.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.applyHidingSetting() } }
        // Another display has another amount of free space, so work the width out again.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCollapsed else { return }
                self.setCollapsed(false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.setCollapsed(true) }
            }
        }
        // Give AppKit a moment to lay the items out before checking their order.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            if self.settings.collapseOnLaunch {
                self.setCollapsed(true)
            }
        }
    }

    // MARK: Layout

    /// The divider starts far to the left so nothing is hidden until the user chooses.
    private static func seedPreferredPositions() {
        let defaults = UserDefaults.standard
        let toggleKey = "NSStatusItem Preferred Position notchamic.toggle"
        let dividerKey = "NSStatusItem Preferred Position notchamic.divider"
        if defaults.object(forKey: toggleKey) == nil { defaults.set(0, forKey: toggleKey) }
        if defaults.object(forKey: dividerKey) == nil { defaults.set(10_000, forKey: dividerKey) }
    }

    private func configureItems() {
        if let button = toggleItem.button {
            button.image = Artwork.toggleGlyph()
            button.imagePosition = .imageOnly
            button.toolTip = "Notchamic"
            button.target = self
            button.action = #selector(toggleClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        dividerItem.button?.image = Artwork.dividerGlyph()
        dividerItem.button?.toolTip = "Notchamic divider – ⌘-drag icons to its left to hide them"

        menu.delegate = self
        rebuildMenu()
        dividerItem.menu = menu
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        if settings.iconHiding {
            let reveal = NSMenuItem(
                title: isCollapsed ? "Show Hidden Items in Menu Bar" : "Hide Items",
                action: #selector(toggleCollapsedFromMenu),
                keyEquivalent: ""
            )
            reveal.target = self
            menu.addItem(reveal)
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quit = NSMenuItem(title: "Quit Notchamic", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// The divider must sit left of the toggle, otherwise collapsing would hide the toggle too.
    private var canCollapse: Bool {
        guard let dividerWindow = dividerItem.button?.window,
              let toggleWindow = toggleItem.button?.window else { return false }
        return dividerWindow.frame.minX < toggleWindow.frame.minX
    }

    var toggleButton: NSStatusBarButton? { toggleItem.button }

    // MARK: Collapse / expand

    func setCollapsed(_ collapsed: Bool) {
        cancelCollapseTimer()
        if collapsed {
            guard settings.iconHiding, !isCollapsed, canCollapse else { return }
            collapse()
            return
        } else {
            guard isCollapsed else { return }
            dividerItem.length = NSStatusItem.variableLength
            dividerItem.button?.image = Artwork.dividerGlyph()
            isCollapsed = false
        }
        isTemporarilyRevealed = false
        removeMouseMonitor()
        rebuildMenu()
    }

    private func stretchDivider(to length: CGFloat) {
        dividerItem.length = length
        dividerItem.button?.image = nil
        isCollapsed = true
    }

    /// Up to macOS 26 any width that is larger than the screen works. macOS 27 ignores a divider that is wider than
    /// the menu bar has room for at all. One that is just too wide for the free space is left out instead, together
    /// with every icon to its left.
    private func collapse() {
        collapseTask = Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) { MenuBarScanner.scan() }.value
            guard let self, !Task.isCancelled, !self.isCollapsed else { return }
            // Without an icon to hide, keep the divider in sight: that is where icons are dragged to.
            guard self.hasIconsToHide(in: items) else {
                self.isTemporarilyRevealed = false
                self.removeMouseMonitor()
                return
            }

            let overflows = MenuBarScanner.hasMenuBarAgent
            self.stretchDivider(to: overflows ? self.freeSpace + 120 : Self.collapsedLength)
            self.isTemporarilyRevealed = false
            self.removeMouseMonitor()
            self.rebuildMenu()

            guard overflows else { return }
            // Without a camera cutout the free space is a guess, so widen until macOS leaves the divider out.
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 400_000_000)
                let isOverflowing = await Task.detached { MenuBarScanner.isOverflowing() }.value
                guard !Task.isCancelled, self.isCollapsed, !isOverflowing else { return }
                self.dividerItem.length += 120
            }
            // It did not work, so do not leave a gap in the menu bar.
            self.setCollapsed(false)
        }
    }

    /// Room between the camera cutout, or the middle of the screen, and the toggle.
    private var freeSpace: CGFloat {
        guard let window = toggleItem.button?.window, let screen = window.screen ?? NSScreen.main else { return 240 }
        let start = screen.auxiliaryTopRightArea.map(\.minX) ?? screen.frame.midX
        return max(0, window.frame.minX - start)
    }

    private func hasIconsToHide(in items: [MenuBarItem]) -> Bool {
        guard let divider = dividerItem.button?.window?.frame else { return false }
        return items.contains { item in
            guard item.bundleID != "com.apple.MenuBarAgent", item.bundleID != Bundle.main.bundleIdentifier else { return false }
            return item.isOverflowed || item.frame.midX < divider.minX
        }
    }

    /// Icons are dragged with ⌘ held. Fold them away a while after the last one was dropped.
    private func watchForDraggedIcons() {
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            guard event.modifierFlags.contains(.command) else { return }
            MainActor.assumeIsolated {
                let mouse = NSEvent.mouseLocation
                // ⌘-clicks elsewhere, on links for example, are none of our business.
                let isInMenuBar = NSScreen.screens.contains { $0.frame.contains(mouse) && mouse.y > $0.visibleFrame.maxY - 4 }
                guard let self, isInMenuBar, self.settings.iconHiding, !self.isCollapsed, self.settings.autoCollapseSeconds > 0 else { return }
                self.cancelCollapseTimer()
                self.collapseTimer = Timer.scheduledTimer(withTimeInterval: self.settings.autoCollapseSeconds, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.setCollapsed(true) }
                }
            }
        }
    }

    /// Expand in place (⌥-click on the toggle, hotkey with ⌥, or the menu).
    func toggleExpandedInPlace() {
        if isCollapsed {
            setCollapsed(false)
            let seconds = settings.autoCollapseSeconds
            if seconds > 0 {
                collapseTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.setCollapsed(true) }
                }
            }
        } else {
            setCollapsed(true)
        }
    }

    /// Opens the bar so a click can reach a hidden item, then folds it back afterwards.
    func revealTemporarily() async {
        guard isCollapsed else { return }
        setCollapsed(false)
        isTemporarilyRevealed = true
        try? await Task.sleep(nanoseconds: 350_000_000)
    }

    /// Call after a click was forwarded to a revealed item: collapse again once the
    /// user's next click (inside or outside the item's menu) has been handled.
    func collapseAfterInteraction() {
        guard isTemporarilyRevealed else { return }
        removeMouseMonitor()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard let self, self.isTemporarilyRevealed else { return }
                self.setCollapsed(true)
            }
        }
        collapseTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isTemporarilyRevealed else { return }
                self.setCollapsed(true)
            }
        }
    }

    private func cancelCollapseTimer() {
        collapseTimer?.invalidate()
        collapseTimer = nil
        collapseTask?.cancel()
        collapseTask = nil
    }

    private func removeMouseMonitor() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }

    // MARK: Actions

    @objc private func toggleClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true

        if isSecondary {
            showMenu(from: sender)
        } else if !settings.iconHiding {
            // No hidden icons to list, so the icon opens the dashboard.
            hub.togglePinned()
        } else if event?.modifierFlags.contains(.option) == true {
            dropdown.hide()
            hub.collapse()
            toggleExpandedInPlace()
        } else {
            dropdown.toggle()
        }
    }

    /// Hotkey entry point.
    func hotkeyPressed() {
        dropdown.hide()
        hub.togglePinned(page: .home)
    }

    private func showMenu(from button: NSStatusBarButton) {
        dropdown.hide()
        hub.collapse()
        rebuildMenu()
        toggleItem.menu = menu
        button.performClick(nil)
        toggleItem.menu = nil
    }

    @objc private func toggleCollapsedFromMenu() {
        dropdown.hide()
        hub.collapse()
        toggleExpandedInPlace()
    }

    @objc func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension MenuBarManager: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }
}
