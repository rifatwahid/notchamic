import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView())
            let window = NSWindow(contentViewController: hosting)
            window.title = "Notchamic"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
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
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.accessibility = Permissions.accessibilityGranted
                self?.screenRecording = Permissions.screenRecordingGranted
            }
        }
    }

    deinit { timer?.invalidate() }
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @StateObject private var permissions = PermissionState()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            GroupBox("Permissions") {
                VStack(alignment: .leading, spacing: 12) {
                    PermissionRow(
                        title: "Accessibility",
                        detail: "Finds your menu bar icons and clicks them for you. Required.",
                        granted: permissions.accessibility,
                        grant: {
                            Permissions.requestAccessibility()
                            Permissions.openAccessibilitySettings()
                        }
                    )
                    Divider()
                    PermissionRow(
                        title: "Screen Recording",
                        detail: "Optional. Lets Notchamic photograph menu bar icons where macOS allows it. Otherwise each icon is shown as its app icon.",
                        granted: permissions.screenRecording,
                        grant: {
                            Permissions.requestScreenRecording()
                            Permissions.openScreenRecordingSettings()
                        }
                    )
                }
                .padding(8)
            }

            GroupBox("How to hide icons") {
                VStack(alignment: .leading, spacing: 8) {
                    step("1", "Hold ⌘ and drag icons in the menu bar to the **left** of the ┃ divider.")
                    step("2", "Click the Notchamic menu bar icon to see everything that is hidden.")
                    step("3", "Rest the pointer on the notch for your dashboard: music, next meeting, AI usage, notes and a focus timer.")
                    step("⌥", "⌥-click the Notchamic menu bar icon to expand the hidden icons in the bar instead.")
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Dashboard cards") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 18) {
                        ForEach(HubCard.optional, id: \.card) { entry in
                            Toggle(entry.title, isOn: Binding(
                                get: { !settings.hiddenCards.contains(entry.card.rawValue) },
                                set: { isOn in
                                    if isOn { settings.hiddenCards.remove(entry.card.rawValue) } else { settings.hiddenCards.insert(entry.card.rawValue) }
                                }
                            ))
                        }
                    }
                    Text("Cards without anything to show hide by themselves.").font(.caption).foregroundStyle(.secondary)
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

            GroupBox("General") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Launch Notchamic at login", isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    ))
                    Toggle("Hide icons as soon as Notchamic starts", isOn: $settings.collapseOnLaunch)
                    Toggle("Open the notch when the pointer rests on it", isOn: $settings.hoverEnabled)
                    Toggle("Open the notch with ⌃⌥N", isOn: $settings.hotkeyEnabled)
                    Picker("Re-hide expanded icons after", selection: $settings.autoCollapseSeconds) {
                        Text("Never").tag(0.0)
                        Text("5 seconds").tag(5.0)
                        Text("10 seconds").tag(10.0)
                        Text("30 seconds").tag(30.0)
                    }
                    .frame(maxWidth: 320)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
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
