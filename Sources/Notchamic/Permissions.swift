import AppKit
import ApplicationServices
import CoreGraphics
import EventKit

/// Notchamic starts and shows its dashboard without any permission. Each of these belongs to one feature, and macOS only
/// asks after a click on it. Keep it that way: nothing may ask at launch, or because a page was opened.
/// - Accessibility: find other apps' menu bar items and press them, only for hiding icons.
/// - Screen Recording: screenshots, text from the screen, and pictures of hidden icons.
/// - Calendar and Reminders: their cards.
/// - Downloads folder: the list next to the clipboard.
enum Permissions {
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }
    static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() }
    static var calendarGranted: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Lets macOS ask. It does that only once: after a no, this opens the place in System Settings to change it.
    @MainActor
    static func allow(_ type: EKEntityType) async {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: return
        case .notDetermined:
            let store = EKEventStore()
            _ = type == .event ? try? await store.requestFullAccessToEvents() : try? await store.requestFullAccessToReminders()
        default: open("x-apple.systempreferences:com.apple.preference.security?Privacy_\(type == .event ? "Calendars" : "Reminders")")
        }
    }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openScreenRecordingSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) {
            NSWorkspace.shared.open(url)
        }
    }
}
