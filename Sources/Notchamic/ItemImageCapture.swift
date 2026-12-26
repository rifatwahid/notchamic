import AppKit
import ScreenCaptureKit

/// Takes pictures of menu bar item windows, including ones that are currently pushed
/// off-screen, so the tray can show what each icon really looks like right now.
enum ItemImageCapture {
    static func capture(_ items: [MenuBarItem], scale: CGFloat) async -> [String: NSImage] {
        guard CGPreflightScreenCaptureAccess() else { return [:] }
        let wanted = items.filter { $0.windowID != nil }
        guard !wanted.isEmpty else { return [:] }

        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return [:]
        }
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })

        var images: [String: NSImage] = [:]
        for item in wanted {
            guard let windowID = item.windowID, let window = windows[windowID] else { continue }

            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int(window.frame.width * scale))
            configuration.height = max(1, Int(window.frame.height * scale))
            configuration.showsCursor = false
            configuration.scalesToFit = false

            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else {
                continue
            }
            images[item.matchKey] = normalized(cgImage, scale: scale)
        }
        return images
    }

    /// The menu bar draws monochrome glyphs light or dark depending on the wallpaper.
    /// The tray is always dark, so dark monochrome glyphs are inverted to stay readable.
    private static func normalized(_ image: CGImage, scale: CGFloat) -> NSImage {
        let width = image.width, height = image.height
        let size = NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return NSImage(cgImage: image, size: size) }

        var weight = 0.0, luminance = 0.0, saturation = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.2 else { continue }
            let r = Double(pixels[index]) / 255 / alpha
            let g = Double(pixels[index + 1]) / 255 / alpha
            let b = Double(pixels[index + 2]) / 255 / alpha
            luminance += (0.299 * r + 0.587 * g + 0.114 * b) * alpha
            saturation += (max(r, g, b) - min(r, g, b)) * alpha
            weight += alpha
        }
        guard weight > 0 else { return NSImage(cgImage: image, size: size) }

        let isDarkMonochrome = luminance / weight < 0.4 && saturation / weight < 0.12
        guard isDarkMonochrome else { return NSImage(cgImage: image, size: size) }

        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = pixels[index + 3]
            pixels[index] = alpha &- min(pixels[index], alpha)
            pixels[index + 1] = alpha &- min(pixels[index + 1], alpha)
            pixels[index + 2] = alpha &- min(pixels[index + 2], alpha)
        }

        let inverted = pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        }
        return NSImage(cgImage: inverted ?? image, size: size)
    }
}
