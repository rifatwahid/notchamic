import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private var closing: NSObjectProtocol?

    func show() {
        if window == nil {
            // As tall as the settings, but never taller than the screen: then they scroll,
            // and only the footer with the Quit button stays in place.
            // The content starts below the title bar, although that is transparent.
            let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height
            let ideal = NSHostingController(rootView: SettingsView()).view.fittingSize.height
                + NSHostingController(rootView: SettingsFooter()).view.fittingSize.height + titleBar
            let room = (NSScreen.main?.visibleFrame.height ?? 800) - 60
            let hosting = NSHostingController(rootView: VStack(spacing: 0) {
                ScrollView { SettingsView() }
                SettingsFooter()
            }.frame(width: 520))
            // The window sets the height. A fixed one here would reach under the title bar and cut off the footer.
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "Notchamic"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 520, height: min(ideal, room)))
            window.center()
            self.window = window
            // Let go of it, so that nothing keeps checking permissions for a window that is gone.
            closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let closing = self?.closing { NotificationCenter.default.removeObserver(closing) }
                    self?.closing = nil
                    self?.window = nil
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Polls the privacy permissions while the settings window is open, so the checkmarks
/// flip as soon as the user grants access in System Settings.
@MainActor
final class PermissionState: ObservableObject {
    @Published var accessibility = Permissions.accessibilityGranted
    @Published var screenRecording = Permissions.screenRecordingGranted
    @Published var calendar = Permissions.calendarGranted
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let accessibility = Permissions.accessibilityGranted, screenRecording = Permissions.screenRecordingGranted
                if accessibility != self.accessibility { self.accessibility = accessibility }
                if screenRecording != self.screenRecording { self.screenRecording = screenRecording }
                let calendar = Permissions.calendarGranted
                if calendar != self.calendar { self.calendar = calendar }
            }
        }
    }

    deinit { timer?.invalidate() }
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @StateObject private var permissions = PermissionState()
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Label("Notchamic works without any permission. macOS only asks when you turn on something that needs one.", systemImage: "hand.raised")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if settings.iconHiding || (settings.usedScreenCapture && !permissions.screenRecording) {
                GroupBox("Permissions") {
                    VStack(alignment: .leading, spacing: 12) {
                        if settings.iconHiding {
                            PermissionRow(
                                title: "Accessibility",
                                detail: "Finds your menu bar icons and clicks them for you. Required to hide icons.",
                                granted: permissions.accessibility,
                                grant: {
                                    Permissions.requestAccessibility()
                                    Permissions.openAccessibilitySettings()
                                }
                            )
                            Divider()
                        }
                        PermissionRow(
                            title: "Screen Recording",
                            detail: "Optional. For screenshots and copying text from the screen.",
                            granted: permissions.screenRecording,
                            grant: {
                                Permissions.requestScreenRecording()
                                Permissions.openScreenRecordingSettings()
                            }
                        )
                    }
                    .padding(8)
                }
            }

            // High up, because this window is also the first thing a new user sees.
            if Statistics.address != nil {
                GroupBox("Help improve Notchamic") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Share anonymous statistics", isOn: Binding(
                            get: { settings.shareStatistics },
                            set: { Statistics.shared.setSharing($0) }
                        ))
                        Text("Once a day, only this: \(Statistics.shared.summary). No name, no ID, and never your music, notes, files or clipboard.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GroupBox("Menu bar icons") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Hide menu bar icons with Notchamic", isOn: $settings.iconHiding)
                    if Settings.macOSHidesIcons {
                        Text("macOS already tucks away icons that don't fit, behind its « button. Turn this on to choose yourself which icons are hidden.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if settings.iconHiding {
                        Divider().padding(.vertical, 2)
                        step("1", "Hold ⌘ and drag icons in the menu bar to the **left** of the ┃ divider.")
                        step("2", "Click the Notchamic menu bar icon to see everything that is hidden.")
                        step("⌥", "⌥-click the Notchamic menu bar icon to expand the hidden icons in the bar instead.")
                        Toggle("Hide icons as soon as Notchamic starts", isOn: $settings.collapseOnLaunch).padding(.top, 4)
                        Picker("Re-hide expanded icons after", selection: $settings.autoCollapseSeconds) {
                            Text("Never").tag(0.0)
                            Text("5 seconds").tag(5.0)
                            Text("10 seconds").tag(10.0)
                            Text("30 seconds").tag(30.0)
                        }
                        .frame(maxWidth: 320)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Dashboard") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        ForEach(HubCard.optional, id: \.card) { entry in
                            Toggle(entry.title, isOn: Binding(
                                get: { !settings.hiddenCards.contains(entry.card.rawValue) && (entry.card != .agenda || permissions.calendar) },
                                set: { isOn in
                                    if isOn { settings.hiddenCards.remove(entry.card.rawValue) } else { settings.hiddenCards.insert(entry.card.rawValue) }
                                    if isOn, entry.card == .agenda { Task { await Permissions.allow(.event) } }
                                }
                            ))
                            .fixedSize()
                            .help(entry.card == .agenda && !permissions.calendar ? "macOS will ask for access to your calendar." : "")
                        }
                    }
                    .font(.system(size: 12))
                    Text("Rest the pointer on the notch or island to open it. Cards without anything to show hide by themselves.").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Text("Background")
                        Slider(value: $settings.transparency, in: 0...1) {} minimumValueLabel: { Text("Black") } maximumValueLabel: { Text("See-through") }
                            .frame(maxWidth: 360)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Alerts that drop out of the notch") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Charger connected or removed, and low battery", isOn: $settings.powerAlerts)
                    Toggle("Bluetooth devices, with their battery", isOn: $settings.bluetoothAlerts)
                    Toggle("Claude Code finished or needs you", isOn: $settings.claudeAlerts)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Updates") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Installed: Notchamic \(UpdateChecker.current)").fontWeight(.semibold)
                            if let version = updates.available {
                                Text("Notchamic \(version) is available").font(.caption).foregroundStyle(Color.brand)
                            } else if let date = updates.lastCheck {
                                Text("Last checked \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let version = updates.available {
                            Button("Update to \(version)…") { updates.openUpdater() }.buttonStyle(.borderedProminent).tint(.brand)
                        } else {
                            Button("Check for updates…") { updates.openUpdater() }
                        }
                    }
                    Toggle("Look for a new version twice a day and tell me in the notch", isOn: $settings.updateChecks)
                }
                .padding(8)
            }

            GroupBox("General") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Launch Notchamic at login", isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    ))
                    Toggle("Keep a clipboard history", isOn: $settings.clipboardHistory)
                        .help("Only in memory. Pinned entries are saved on this Mac, unencrypted.")
                    Toggle("Show Notchamic in the menu bar", isOn: Binding(
                        get: { settings.showsMenuBarIcon },
                        set: { settings.menuBarIcon = $0 }
                    ))
                    .disabled(settings.iconHiding)
                    .help(settings.iconHiding ? "Hiding menu bar icons needs it." : "")
                    Toggle("Open the notch when the pointer rests on it", isOn: $settings.hoverEnabled)
                    Toggle("Open the notch with ⌃⌥N", isOn: $settings.hotkeyEnabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding([.horizontal, .bottom], 24)
        .padding(.top, 12)
        .frame(width: 520)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 68, height: 68)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notchamic").font(.system(size: 22, weight: .bold))
                Text("Your Mac's notch or Dynamic Island, put to work.")
                    .foregroundStyle(.secondary)
                Text("Version \(UpdateChecker.current)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
    }

    private func step(_ marker: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(marker)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.secondary.opacity(0.2)))
            Text(text)
        }
    }
}

/// Always visible below the scrolling settings.
private struct SettingsFooter: View {
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("To open Settings, click the gear in the dashboard, or open Notchamic again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Notchamic") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .frame(width: 520)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let grant: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(granted ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted {
                Button("Grant…", action: grant)
            }
        }
    }
}
