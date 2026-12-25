import SwiftUI

extension Color {
    /// Iris, the colour of the logo, for the black panels.
    static let brand = Color(red: 0.61, green: 0.49, blue: 1)
}

/// Template glyphs drawn in code so the app has no asset catalog.
enum Artwork {
    /// A notch hanging from the top bar with an island inside it.
    static func toggleGlyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 12.5, width: 18, height: 2.5), xRadius: 1.25, yRadius: 1.25).fill()
            let notch = NSBezierPath(roundedRect: NSRect(x: 3, y: 1.5, width: 14, height: 12.5), xRadius: 4, yRadius: 4)
            notch.append(NSBezierPath(roundedRect: NSRect(x: 5.75, y: 5, width: 8.5, height: 4), xRadius: 2, yRadius: 2))
            notch.windingRule = .evenOdd
            notch.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The thin divider shown while the menu bar is expanded. Items placed to its
    /// left are the ones Notchamic hides.
    static func dividerGlyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 8, height: 16), flipped: false) { _ in
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: 3.4, y: 1.5, width: 1.2, height: 13), xRadius: 0.6, yRadius: 0.6).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
