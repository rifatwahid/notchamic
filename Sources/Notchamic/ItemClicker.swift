import AppKit
import ApplicationServices

/// Forwards a click on a tray icon to the real menu bar item.
@MainActor
enum ItemClicker {
    enum Kind {
        case primary
        case secondary
    }

    static func click(_ item: MenuBarItem, kind: Kind, manager: MenuBarManager) async {
        manager.hub.collapse()
        manager.dropdown.hide()

        let wasCollapsed = manager.isCollapsed
        if wasCollapsed {
            await manager.revealTemporarily()
        }

        // The item moved when the bar opened, so find it again.
        let current = await Task.detached { MenuBarScanner.scan() }.value
        let target = item.isOverflowed
            ? MenuBarScanner.shownItem(for: item, in: current) ?? item
            : current.first { $0.matchKey == item.matchKey } ?? item

        let action = kind == .primary ? kAXPressAction : "AXShowMenu"
        let result = AXUIElementPerformAction(target.element, action as CFString)
        if result != .success {
            syntheticClick(at: CGPoint(x: target.frame.midX, y: target.frame.midY), kind: kind)
        }

        if wasCollapsed {
            manager.collapseAfterInteraction()
        }
    }

    /// Fallback for apps whose items do not support AXPress.
    private static func syntheticClick(at point: CGPoint, kind: Kind) {
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) = kind == .primary
            ? (.leftMouseDown, .leftMouseUp, .left)
            : (.rightMouseDown, .rightMouseUp, .right)
        let origin = CGEvent(source: nil)?.location
        CGEvent(mouseEventSource: nil, mouseType: down, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: nil, mouseType: up, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
        if let origin {
            CGWarpMouseCursorPosition(origin)
        }
    }
}
