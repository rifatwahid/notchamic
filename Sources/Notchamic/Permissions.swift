import AppKit
import ApplicationServices
import CoreGraphics
import EventKit

/// The two permissions that macOS does not ask for by itself. Both are optional:
/// - Accessibility: find other apps' menu bar items and press them, only for hiding icons.
/// - Screen Recording: screenshots, text from the screen, and pictures of hidden icons.
enum Permissions {
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }
    static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() }
    /// macOS asks for these two only once. After a no, only System Settings can change it.
    static var calendarRefused: Bool { isRefused(.event) }
    static var remindersRefused: Bool { isRefused(.reminder) }

    private static func isRefused(_ type: EKEntityType) -> Bool {
        ![.fullAccess, .notDetermined].contains(EKEventStore.authorizationStatus(for: type))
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

    static func openCalendarSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    }

    static func openRemindersSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) {
            NSWorkspace.shared.open(url)
        }
    }
}
