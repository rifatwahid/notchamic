import AppKit
import SwiftUI

// MARK: Tools page

/// System stats, quick actions, reminders, world clocks and recent clips.
struct ToolsView: View {
    @ObservedObject var stats: SystemStats
    @ObservedObject var actions: QuickActions
    @ObservedObject var reminders: RemindersStore
    @ObservedObject var clocks: WorldClockStore
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var layout: HubLayout
    let onDismiss: () -> Void

    var body: some View {
        CardRow {
            StatsCard(stats: stats).card(.stats)
            ActionsCard(actions: actions, onDismiss: onDismiss).card(.actions)
            if layout.shows(.reminders, on: .tools) { RemindersCard(store: reminders).card(.reminders) }
            ClocksCard(store: clocks).card(.clocks)
            if layout.shows(.clips, on: .tools) { RecentClipsCard(store: clipboard).card(.clips) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StatsCard: View {
    @ObservedObject var stats: SystemStats

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption("System")
            meter("CPU", value: stats.cpu, detail: "\(Int(stats.cpu * 100))%")
            meter("Memory", value: ratio(stats.memoryUsed, stats.memoryTotal),
                  detail: "\(Self.gigabytes(stats.memoryUsed)) / \(Self.gigabytes(stats.memoryTotal))")
            meter("Disk", value: ratio(stats.diskUsed, stats.diskTotal),
                  detail: "\(Self.gigabytes(stats.diskUsed)) / \(Self.gigabytes(stats.diskTotal))")
            HStack {
                Label(Self.rate(stats.downloadRate), systemImage: "arrow.down")
                Spacer()
                Label(Self.rate(stats.uploadRate), systemImage: "arrow.up")
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .card()
    }

    private func meter(_ title: String, value: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 10, weight: .semibold))
                Spacer()
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(color(for: value)).frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .frame(height: 4)
        }
    }

    private func color(for value: Double) -> Color {
        value > 0.85 ? .red : (value > 0.65 ? .orange : .brand)
    }

    private func ratio(_ used: Double, _ total: Double) -> Double { total > 0 ? used / total : 0 }

    private static func gigabytes(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        return gb >= 100 ? String(format: "%.0fG", gb) : String(format: "%.1fG", gb)
    }

    private static func rate(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1_024: return "0 K/s"
        case ..<1_048_576: return String(format: "%.0f K/s", bytesPerSecond / 1_024)
        default: return String(format: "%.1f M/s", bytesPerSecond / 1_048_576)
        }
    }
}

private struct ActionsCard: View {
    @ObservedObject var actions: QuickActions
    let onDismiss: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = actions.message {
                caption(message).foregroundStyle(Color.green)
            } else {
                caption("Quick actions")
            }
            LazyVGrid(columns: columns, spacing: 6) {
                tile("cup.and.saucer.fill", "Awake", active: actions.keepAwake) { actions.toggleKeepAwake() }
                tile("moon.fill", "Dark", active: actions.darkMode) { actions.toggleDarkMode() }
                tile(actions.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", "Mute", active: actions.muted) { actions.toggleMute() }
                tile("camera.viewfinder", "Capture") { later(0.35) { actions.screenshot() } }
                tile("text.viewfinder", "Copy text") { later(0.35) { actions.copyTextFromScreen() } }
                tile("eyedropper", "Color") { later(0.35) { actions.pickColor() } }
            }
            Button { actions.sleepDisplay() } label: {
                Label("Sleep display", systemImage: "display").font(.system(size: 10, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .card()
    }

    /// Closes the hub first so it does not end up in the capture.
    private func later(_ delay: Double, _ work: @escaping () -> Void) {
        onDismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func tile(_ symbol: String, _ title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(title).font(.system(size: 9, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(active ? Color.brand.opacity(0.8) : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}

private struct RemindersCard: View {
    @ObservedObject var store: RemindersStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("Reminders")
            switch store.status {
            case .unknown:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .denied:
                VStack(spacing: 5) {
                    Text("Reminders access is off").font(.system(size: 12, weight: .semibold))
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                if store.items.isEmpty {
                    Text("All done.").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(store.items.prefix(6)) { item in
                                HStack(alignment: .top, spacing: 6) {
                                    Button { store.complete(item) } label: {
                                        Image(systemName: "circle").font(.system(size: 12)).foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(item.title).font(.system(size: 11)).lineLimit(1)
                                        if let due = item.due {
                                            Text(due.formatted(date: .abbreviated, time: .omitted))
                                                .font(.system(size: 9))
                                                .foregroundStyle(due < Date() ? Color.red : Color.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                TextField("Add reminder", text: $store.newTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.1)))
                    .onSubmit { store.add() }
            }
        }
        .card()
    }
}

private struct ClocksCard: View {
    @ObservedObject var store: WorldClockStore

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 5) {
                caption("Time")
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(context.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Divider().opacity(0.3)
                ForEach(store.zoneIDs, id: \.self) { id in
                    HStack {
                        Text(WorldClockStore.city(for: id)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(Self.time(context.date, in: id)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.system(size: 10))
                    .contextMenu { Button("Remove") { store.remove(id) } }
                }
                if store.zoneIDs.count < 4 {
                    Menu {
                        ForEach(WorldClockStore.choices.filter { !store.zoneIDs.contains($0.id) }, id: \.id) { choice in
                            Button(choice.city) { store.add(choice.id) }
                        }
                    } label: {
                        Label("Add", systemImage: "plus").font(.system(size: 10))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
            .card()
        }
    }

    private static func time(_ date: Date, in id: String) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = TimeZone(identifier: id) ?? .current
        return date.formatted(style)
    }
}

private struct RecentClipsCard: View {
    @ObservedObject var store: ClipboardStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("Recent clips")
            if store.filtered.isEmpty {
                Text("Nothing copied yet.").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(Array(store.filtered.prefix(4))) { entry in
                    Button { store.copy(entry) } label: {
                        HStack(spacing: 4) {
                            Text(entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if store.lastCopiedID == entry.id {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.green)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .card()
    }
}

// MARK: Extras page

/// Window layouts, device batteries and recent downloads.
struct ExtrasView: View {
    @ObservedObject var devices: DeviceBatteries
    @ObservedObject var downloads: DownloadsStore
    @ObservedObject var layout: HubLayout

    var body: some View {
        CardRow {
            WindowsCard().card(.windows)
            if layout.shows(.devices, on: .extras) { DevicesCard(devices: devices).card(.devices) }
            if layout.shows(.downloads, on: .extras) { DownloadsCard(store: downloads).card(.downloads) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WindowsCard: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption("Window layouts")
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(WindowLayouts.Layout.allCases) { layout in
                    Button { WindowLayouts.apply(layout) } label: {
                        Image(systemName: layout.symbol)
                            .font(.system(size: 17))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(layout.title)
                }
            }
            Button { WindowLayouts.moveToNextDisplay() } label: {
                Label("Move to next display", systemImage: "rectangle.on.rectangle").font(.system(size: 10, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Text("Applies to the window you were using.")
                .font(.system(size: 9))
                .foregroundStyle(Color.white.opacity(0.35))
            Spacer(minLength: 0)
        }
        .card()
    }
}

private struct DevicesCard: View {
    @ObservedObject var devices: DeviceBatteries

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption("Devices")
            if devices.devices.isEmpty {
                VStack(spacing: 4) {
                    if devices.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "airpodspro").font(.system(size: 22)).foregroundStyle(.secondary)
                        Text("No Bluetooth batteries").font(.system(size: 11, weight: .semibold))
                        Text("Connect AirPods, a keyboard or a mouse.").font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(devices.devices) { device in
                            HStack(spacing: 8) {
                                Image(systemName: device.symbol).font(.system(size: 14)).frame(width: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                    Text(device.levels.map { $0.label.isEmpty ? "\($0.percent)%" : "\($0.label) \($0.percent)%" }.joined(separator: "  "))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
        }
        .card()
    }
}

private struct DownloadsCard: View {
    @ObservedObject var store: DownloadsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("Recent downloads")
            if store.items.isEmpty {
                Text("Nothing in Downloads.").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(store.items) { item in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 20, height: 20)
                                Text(item.url.lastPathComponent).font(.system(size: 10)).lineLimit(1)
                                Spacer(minLength: 2)
                                Text(item.date, style: .relative).font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
                            .contentShape(Rectangle())
                            .onTapGesture { NSWorkspace.shared.open(item.url) }
                            .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
                            .contextMenu { Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } }
                        }
                    }
                }
            }
        }
        .card()
    }
}
