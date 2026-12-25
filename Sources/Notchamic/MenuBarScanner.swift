import AppKit
import ApplicationServices
import CoreGraphics

/// One icon in the system menu bar, owned by some other app.
struct MenuBarItem: Identifiable, @unchecked Sendable {
    let id: String
    let pid: pid_t
    let appName: String
    let bundleID: String?
    let title: String
    /// Global coordinates, origin at the top-left of the primary display.
    var frame: CGRect
    /// Only known when Screen Recording is granted (the window list hides status windows otherwise).
    var windowID: CGWindowID?
    let element: AXUIElement
    /// macOS 27 left this icon out because the menu bar is full. `element` is its place in the bar then.
    var isOverflowed = false

    var displayName: String {
        if title.isEmpty || title == appName { return appName }
        return "\(appName) – \(title)"
    }

    /// Identity that survives a rescan, used to find the same item after the bar relayouts.
    var matchKey: String { "\(pid)|\(id)" }
}

enum MenuBarScanner {
    /// Walks every running app's extras menu bar through the Accessibility API.
    /// Blocking: call it off the main thread.
    static func scan() -> [MenuBarItem] {
        guard AXIsProcessTrusted() else { return [] }

        var items: [MenuBarItem] = []
        let ownPID = ProcessInfo.processInfo.processIdentifier

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy != .prohibited, app.processIdentifier != ownPID else { continue }
            items.append(contentsOf: menuBarItems(for: app))
        }

        attachWindowIDs(to: &items)
        items.append(contentsOf: overflowedItems(besides: items))
        return items
    }

    // MARK: Overflow (macOS 27)

    private static let agentBundleID = "com.apple.MenuBarAgent"

    /// From macOS 27 on, one process lays out the whole menu bar and drops the icons that do not fit.
    static var hasMenuBarAgent: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).isEmpty
    }

    /// Whether macOS shows its « button, which means that something does not fit.
    static func isOverflowing() -> Bool { !overflowButtons().isEmpty }

    private static func overflowButtons() -> [CGRect] {
        agentElements(kAXExtrasMenuBarAttribute).flatMap(children)
            .filter { string($0, "AXIdentifier") == "menu-bar-overflow-indicator" }
            .compactMap { button in
                guard let origin = point(button, kAXPositionAttribute), let size = size(button, kAXSizeAttribute) else { return nil }
                return CGRect(origin: origin, size: size)
            }
    }

    /// Apps no longer list an icon that does not fit, but the menu bar keeps a place for it, which holds
    /// the app that owns it. The places of hidden icons are behind the « button and to its left.
    private static func overflowedItems(besides listed: [MenuBarItem]) -> [MenuBarItem] {
        let buttons = overflowButtons()
        guard !buttons.isEmpty else { return [] }
        var result: [MenuBarItem] = []
        for window in agentElements(kAXWindowsAttribute) {
            guard let corner = point(window, kAXPositionAttribute), let area = size(window, kAXSizeAttribute), area.height < 100,
                  let button = buttons.first(where: { CGRect(origin: corner, size: area).intersects($0) }) else { continue }
            for place in children(window) {
                guard let owner = children(place).first(where: { string($0, kAXRoleAttribute) == kAXApplicationRole }),
                      let origin = point(place, kAXPositionAttribute),
                      let size = size(place, kAXSizeAttribute) else { continue }
                var pid: pid_t = 0
                guard AXUIElementGetPid(owner, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier,
                      let app = NSRunningApplication(processIdentifier: pid),
                      app.activationPolicy != .prohibited,
                      app.bundleIdentifier != Bundle.main.bundleIdentifier else { continue }
                let frame = CGRect(origin: origin, size: size)
                guard frame.midX < button.maxX else { continue }
                // There is a copy of the menu bar for each space.
                if result.contains(where: { $0.pid == pid && $0.frame == frame }) { continue }
                if listed.contains(where: { $0.pid == pid && abs($0.frame.midX - frame.midX) < 4 }) { continue }

                let appName = app.localizedName ?? app.bundleIdentifier ?? "pid \(pid)"
                let number = result.filter { $0.pid == pid }.count
                result.append(MenuBarItem(
                    id: "overflow-\(number)", pid: pid, appName: appName, bundleID: app.bundleIdentifier,
                    title: "", frame: frame, windowID: nil, element: place, isOverflowed: true
                ))
            }
        }
        return result
    }

    /// The icon that is now shown at the place of an overflowed one, after the bar made room.
    static func shownItem(for item: MenuBarItem, in items: [MenuBarItem]) -> MenuBarItem? {
        let candidates = items.filter { $0.pid == item.pid && !$0.isOverflowed }
        if let origin = point(item.element, kAXPositionAttribute), let size = size(item.element, kAXSizeAttribute) {
            let x = origin.x + size.width / 2
            if let match = candidates.first(where: { abs($0.frame.midX - x) < 4 }) { return match }
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    private static func agentElements(_ attribute: String) -> [AXUIElement] {
        NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).flatMap { app -> [AXUIElement] in
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.5)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value else { return [] }
            if CFGetTypeID(value) == AXUIElementGetTypeID() { return [value as! AXUIElement] }
            return value as? [AXUIElement] ?? []
        }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func menuBarItems(for app: NSRunningApplication) -> [MenuBarItem] {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var extras: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extras) == .success,
              let extras, CFGetTypeID(extras) == AXUIElementGetTypeID() else { return [] }
        let bar = extras as! AXUIElement

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else { return [] }

        let appName = app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)"
        var result: [MenuBarItem] = []

        for (index, child) in children.enumerated() {
            AXUIElementSetMessagingTimeout(child, 0.25)
            guard let position = point(child, kAXPositionAttribute),
                  let size = size(child, kAXSizeAttribute),
                  size.width > 0 else { continue }

            let identifier = string(child, "AXIdentifier")
            let title = string(child, kAXTitleAttribute) ?? string(child, kAXDescriptionAttribute) ?? ""
            result.append(MenuBarItem(
                id: identifier ?? "\(index)",
                pid: app.processIdentifier,
                appName: appName,
                bundleID: app.bundleIdentifier,
                title: title,
                frame: CGRect(origin: position, size: size),
                windowID: nil,
                element: child
            ))
        }
        return result
    }

    private static func attachWindowIDs(to items: inout [MenuBarItem]) {
        guard CGPreflightScreenCaptureAccess(),
              let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return }

        let statusWindows = list.filter { ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.statusWindow)) }
        for index in items.indices {
            let item = items[index]
            var best: (id: CGWindowID, distance: CGFloat)?
            for window in statusWindows {
                guard (window[kCGWindowOwnerPID as String] as? pid_t) == item.pid,
                      let number = window[kCGWindowNumber as String] as? CGWindowID,
                      let dict = window[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
                let distance = abs(bounds.minX - item.frame.minX) + abs(bounds.width - item.frame.width)
                if distance < 4, distance < (best?.distance ?? .greatestFiniteMagnitude) {
                    best = (number, distance)
                }
            }
            items[index].windowID = best?.id
        }
    }

    // MARK: Hidden-item detection

    /// The x coordinate where the usable part of the menu bar starts on `screen`.
    /// On a notched display this is the right edge of the notch; icons left of it
    /// are covered. Everything left of the screen is pushed out of view.
    @MainActor
    static func visibleLeftEdge(of screen: NSScreen) -> CGFloat {
        if let area = screen.auxiliaryTopRightArea, !area.isEmpty {
            return area.minX
        }
        return screen.frame.minX
    }

    /// Top of `screen` in the top-left global coordinate space AX uses.
    @MainActor
    static func topY(of screen: NSScreen) -> CGFloat {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        return primaryHeight - screen.frame.maxY
    }

    /// Items that belong to `screen` but cannot be seen: collapsed away by the divider,
    /// pushed off the left edge, covered by the notch, or parked by macOS below the bar
    /// (it moves overflowing icons to the bottom-left corner of the screen).
    @MainActor
    static func hiddenItems(in items: [MenuBarItem], on screen: NSScreen, minimumVisibleX: CGFloat? = nil) -> [MenuBarItem] {
        let edge = max(visibleLeftEdge(of: screen), minimumVisibleX ?? -.infinity)
        let top = topY(of: screen)
        let hasIsland = NotchGeometry(screen: screen).hasIsland
        let screenRect = CGRect(x: screen.frame.minX, y: top, width: screen.frame.width, height: screen.frame.height)

        return items
            .filter { item in
                if item.isOverflowed { return screenRect.intersects(item.frame) }
                // Wider than the screen: that is a stretched divider, not an icon.
                guard item.frame.width < 400 else { return false }
                let inBar = item.frame.minY >= top - 4 && item.frame.minY <= top + 60
                // macOS draws the Dynamic Island from here too. It floats below the top edge,
                // while real menu bar items of this process start at the edge.
                if hasIsland, item.bundleID == "com.apple.MenuBarAgent", inBar, item.frame.minY > top + 2 { return false }
                if inBar { return item.frame.minX < edge - 1 }
                let parked = item.frame.minY > top + 60 && screenRect.intersects(item.frame)
                return parked
            }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    // MARK: AX helpers

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let string = value as? String, !string.isEmpty else { return nil }
        return string
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }
}
