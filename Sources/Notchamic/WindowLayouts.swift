import AppKit
import ApplicationServices

/// Snaps the front app's focused window to a layout, using the Accessibility API.
/// The hub is a non-activating panel, so the front app is still the one the user was in.
@MainActor
enum WindowLayouts {
    enum Layout: CaseIterable, Identifiable {
        case leftHalf, rightHalf, topHalf, bottomHalf
        case maximize, center, firstThird, lastThird

        var id: Self { self }

        var symbol: String {
            switch self {
            case .leftHalf: return "rectangle.lefthalf.filled"
            case .rightHalf: return "rectangle.righthalf.filled"
            case .topHalf: return "rectangle.tophalf.filled"
            case .bottomHalf: return "rectangle.bottomhalf.filled"
            case .maximize: return "rectangle.inset.filled"
            case .center: return "rectangle.center.inset.filled"
            case .firstThird: return "rectangle.leadingthird.inset.filled"
            case .lastThird: return "rectangle.trailingthird.inset.filled"
            }
        }

        var title: String {
            switch self {
            case .leftHalf: return "Left half"
            case .rightHalf: return "Right half"
            case .topHalf: return "Top half"
            case .bottomHalf: return "Bottom half"
            case .maximize: return "Maximize"
            case .center: return "Center"
            case .firstThird: return "Left third"
            case .lastThird: return "Right third"
            }
        }

        /// Fraction of the screen's usable area: x, y, width, height from the top-left.
        var unitRect: CGRect {
            switch self {
            case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
            case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
            case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
            case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
            case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
            case .center: return CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)
            case .firstThird: return CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)
            case .lastThird: return CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)
            }
        }
    }

    @discardableResult
    static func apply(_ layout: Layout) -> Bool {
        guard let window = focusedWindow(), let frame = frame(of: window) else { return false }
        let screen = screen(containing: frame) ?? NSScreen.main
        guard let screen else { return false }
        let area = axRect(for: screen.visibleFrame)
        let unit = layout.unitRect
        let target = CGRect(
            x: area.minX + area.width * unit.minX,
            y: area.minY + area.height * unit.minY,
            width: area.width * unit.width,
            height: area.height * unit.height
        ).integral
        return set(window, frame: target)
    }

    /// Moves the window to the next display, keeping its relative position and size.
    @discardableResult
    static func moveToNextDisplay() -> Bool {
        guard NSScreen.screens.count > 1, let window = focusedWindow(), let frame = frame(of: window),
              let current = screen(containing: frame),
              let index = NSScreen.screens.firstIndex(of: current) else { return false }
        let next = NSScreen.screens[(index + 1) % NSScreen.screens.count]
        let from = axRect(for: current.visibleFrame), to = axRect(for: next.visibleFrame)
        let target = CGRect(
            x: to.minX + (frame.minX - from.minX) / from.width * to.width,
            y: to.minY + (frame.minY - from.minY) / from.height * to.height,
            width: min(frame.width / from.width * to.width, to.width),
            height: min(frame.height / from.height * to.height, to.height)
        ).integral
        return set(window, frame: target)
    }

    // MARK: Accessibility

    private static func focusedWindow() -> AXUIElement? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef else { return nil }
        var position = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func set(_ window: AXUIElement, frame: CGRect) -> Bool {
        var origin = frame.origin, size = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin), let sizeValue = AXValueCreate(.cgSize, &size) else { return false }
        // Size first, then position, then size again: some apps clamp the size against
        // the old position, and the screen edge can otherwise shrink the result.
        let first = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let move = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        let second = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        return first == .success || move == .success || second == .success
    }

    // MARK: Coordinates

    /// AppKit rects are bottom-left based; Accessibility is top-left based from the primary display.
    private static func axRect(for rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? rect.maxY
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func screen(containing axFrame: CGRect) -> NSScreen? {
        let center = CGPoint(x: axFrame.midX, y: axFrame.midY)
        return NSScreen.screens.first { axRect(for: $0.frame).contains(center) }
    }
}
