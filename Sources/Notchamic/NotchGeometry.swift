import AppKit

/// The part of the screen that the camera takes: a notch, or the smaller island below the edge.
struct Cutout {
    let isIsland: Bool
    let topInset: CGFloat
    let size: CGSize

    /// - Parameters:
    ///   - inset: height of the strip beside the cutout (`safeAreaInsets.top`).
    ///   - width: gap between the two usable parts of that strip.
    init(screenWidth: CGFloat, inset: CGFloat, width: CGFloat) {
        // There is no API that tells the two apart, but a notch takes about 12% of the
        // screen width and the island about 4%, in every scaled resolution.
        isIsland = width < screenWidth * 0.08
        // The island starts 15% down the strip.
        topInset = isIsland ? (inset * 0.15 * 2).rounded() / 2 : 0
        size = CGSize(width: width, height: inset - topInset)
    }
}

/// `-simulateDisplay notch|island|none` lays everything out for another kind of display, to
/// check it on a Mac that does not have one.
enum SimulatedDisplay: String {
    case notch, island, none

    static let current = UserDefaults.standard.string(forKey: "simulateDisplay").flatMap(SimulatedDisplay.init)

    /// Measures of a 14-inch MacBook Pro with a notch, and of one with the island.
    func cutout(on screenWidth: CGFloat) -> Cutout? {
        switch self {
        case .notch: return Cutout(screenWidth: screenWidth, inset: (screenWidth * 32 / 1512).rounded(), width: (screenWidth * 185 / 1512).rounded())
        case .island: return Cutout(screenWidth: screenWidth, inset: (screenWidth * 47.5 / 1800 * 2).rounded() / 2, width: (screenWidth * 70 / 1800).rounded())
        case .none: return nil
        }
    }
}

/// Where the notch hub sits on a display.
struct NotchGeometry {
    /// Largest size of the expanded black shape. With few cards it is narrower.
    static let contentSize = CGSize(width: 1000, height: 232)
    /// The row of page buttons in the header.
    static let tabsWidth: CGFloat = CGFloat(NotchPage.allCases.count) * 38 - 4
    /// Room around the shape for the drop shadow.
    static let margin: CGFloat = 24

    let screen: NSScreen
    let hasNotch: Bool
    /// The cutout is a small island floating below the top edge instead of a notch.
    /// macOS draws its own Dynamic Island there.
    let hasIsland: Bool
    /// Gap between the top of the screen and the cutout; 0 for a notch.
    let topInset: CGFloat
    /// The physical notch or island, or a small pill on displays without one.
    let notchSize: CGSize

    init(screen: NSScreen) {
        self.screen = screen
        let cutout: Cutout?
        if let simulated = SimulatedDisplay.current {
            cutout = simulated.cutout(on: screen.frame.width)
        } else if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            cutout = Cutout(screenWidth: screen.frame.width, inset: screen.safeAreaInsets.top, width: right.minX - left.maxX)
        } else {
            cutout = nil
        }
        hasNotch = cutout != nil
        hasIsland = cutout?.isIsland ?? false
        topInset = cutout?.topInset ?? 0
        notchSize = cutout?.size ?? CGSize(width: 96, height: 5)
    }

    /// The notch display if there is one, otherwise the main display.
    static func preferredScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Tab bar height; on a notched display this is the notch height.
    var headerHeight: CGFloat { hasNotch ? notchSize.height : 38 }

    /// Small hover zone while the hub is closed.
    var collapsedFrame: NSRect {
        let width = hasNotch ? notchSize.width + 16 : 220
        let height = hasNotch ? notchSize.height + topInset : 4
        return NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
    }

    /// Room above an alert's text, so that nothing sits behind the cutout.
    var alertTopSpace: CGFloat { hasNotch ? notchSize.height : 8 }

    var alertSize: CGSize {
        CGSize(width: AlertCenter.size.width, height: AlertCenter.size.height + alertTopSpace)
    }

    /// An alert in screen coordinates.
    var alertFrame: NSRect {
        let height = alertSize.height + topInset
        return NSRect(x: screen.frame.midX - alertSize.width / 2, y: screen.frame.maxY - height, width: alertSize.width, height: height)
    }

    /// From the middle of the screen to the page buttons. macOS widens its island while something plays.
    var headerGap: CGFloat { max(notchSize.width / 2 + 12, hasIsland ? 96 : 24) }

    var expandedFrame: NSRect {
        let width = Self.contentSize.width + Self.margin * 2
        let height = Self.contentSize.height + topInset + Self.margin
        return NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
    }
}

enum NotchPage: String, CaseIterable, Identifiable {
    case home, ai, tools, extras, clipboard, files, mirror

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .ai: return "sparkles"
        case .tools: return "wrench.and.screwdriver"
        case .extras: return "square.grid.2x2"
        case .clipboard: return "doc.on.clipboard"
        case .files: return "tray.and.arrow.down"
        case .mirror: return "camera"
        }
    }

    var title: String {
        switch self {
        case .home: return "Dashboard"
        case .ai: return "AI usage"
        case .tools: return "Tools"
        case .extras: return "Windows, devices & downloads"
        case .clipboard: return "Clipboard"
        case .files: return "File tray"
        case .mirror: return "Mirror"
        }
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var isExpanded = false
    @Published var page: NotchPage = .home
    @Published var geometry: NotchGeometry

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }
}
