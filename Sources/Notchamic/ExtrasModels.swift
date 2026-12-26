import AppKit
import Foundation
import Vision

/// Battery levels of connected Bluetooth devices (AirPods, keyboards, mice, ...).
@MainActor
final class DeviceBatteries: ObservableObject {
    struct Device: Identifiable {
        let id: String
        let name: String
        let levels: [(label: String, percent: Int)]
        let symbol: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var isLoading = false

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        Task { [weak self] in
            let parsed = await Task.detached(priority: .utility) { Self.read() }.value
            self?.devices = parsed
            self?.isLoading = false
        }
    }

    /// Those that report a battery.
    nonisolated static func read() -> [Device] { connected()?.filter { !$0.levels.isEmpty } ?? [] }

    /// system_profiler lists connected Bluetooth devices with their battery keys, without the Bluetooth permission.
    /// Nothing if it fails.
    nonisolated static func connected() -> [Device]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }

        var result: [Device] = []
        for section in sections {
            for entry in (section["device_connected"] as? [[String: [String: Any]]]) ?? [] {
                for (name, info) in entry {
                    var levels: [(String, Int)] = []
                    for (key, label) in [("device_batteryLevelMain", ""), ("device_batteryLevelLeft", "L"),
                                         ("device_batteryLevelRight", "R"), ("device_batteryLevelCase", "Case")] {
                        if let text = info[key] as? String, let value = Int(text.replacingOccurrences(of: "%", with: "")) {
                            levels.append((label, value))
                        }
                    }
                    let kind = (info["device_minorType"] as? String ?? "").lowercased()
                    let symbol = kind.contains("headphone") || name.lowercased().contains("airpods") ? "airpodspro"
                        : kind.contains("keyboard") ? "keyboard"
                        : kind.contains("mouse") || kind.contains("trackpad") ? "computermouse" : "dot.radiowaves.left.and.right"
                    result.append(Device(id: info["device_address"] as? String ?? name, name: name, levels: levels, symbol: symbol))
                }
            }
        }
        return result.sorted { $0.name < $1.name }
    }
}

/// Newest files in ~/Downloads.
@MainActor
final class DownloadsStore: ObservableObject {
    struct Item: Identifiable {
        let url: URL
        let date: Date
        var id: URL { url }
    }

    @Published private(set) var items: [Item] = []

    /// macOS asks for access to the folder the first time, so this waits until the list is wanted.
    func turnOn() {
        Settings.shared.recentDownloads = true
        refresh()
    }

    func refresh() {
        guard Settings.shared.recentDownloads else { return }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard let folder,
              let urls = try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return }
        items = urls
            .compactMap { url -> Item? in
                guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
                return Item(url: url, date: date)
            }
            .sorted { $0.date > $1.date }
            .prefix(6)
            .map { $0 }
    }
}

/// Grabs a screen region and copies the text in it to the clipboard.
enum ScreenOCR {
    static func run(onFinish: @escaping @MainActor (_ title: String, _ detail: String) -> Void) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notchamic-ocr-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        process.terminationHandler = { _ in
            defer { try? FileManager.default.removeItem(at: file) }
            guard let image = NSImage(contentsOf: file),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return // Escape was pressed.
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cgImage).perform([request])
            let text = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            Task { @MainActor in
                guard !text.isEmpty else { return onFinish("No text found", "Try a larger area") }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                onFinish("Text copied", "\(text.count) characters")
            }
        }
        try? process.run()
    }
}
