import AppKit
import CoreAudio
import IOKit.hid
import IOKit.ps
import SwiftUI

/// Alerts for the charger, a low battery and Bluetooth devices that come and go.
/// Everything here is told by macOS; nothing is polled.
@MainActor
final class DeviceAlerts {
    private let alerts: AlertCenter
    private let settings = Settings.shared

    init(alerts: AlertCenter) {
        self.alerts = alerts
    }

    func start() {
        startPower()
        updateBluetooth()
    }

    // MARK: Power

    private static let lowLevels = [20, 10, 5]
    private var power: Power?

    private func startPower() {
        power = Power.read()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let alerts = Unmanaged<DeviceAlerts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { alerts.powerChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func powerChanged() {
        guard let now = Power.read() else { return }
        let before = power
        power = now
        guard let before, settings.powerAlerts, let alert = Self.alert(from: before, to: now) else { return }
        alerts.post(alert)
    }

    private static func alert(from before: Power, to now: Power) -> IslandAlert? {
        if now.pluggedIn != before.pluggedIn {
            return now.pluggedIn
                ? IslandAlert(symbol: "bolt.fill", tint: .green, title: "Charger connected", detail: "Battery at \(now.percent)%")
                : IslandAlert(symbol: "battery.75percent", tint: .white, title: "On battery", detail: "\(now.percent)% left")
        }
        // Once per level, when the charge falls to it.
        guard !now.pluggedIn, lowLevels.contains(where: { before.percent > $0 && now.percent <= $0 }) else { return nil }
        return IslandAlert(symbol: "battery.25percent", tint: .red, title: "Battery low", detail: "\(now.percent)% left. Connect the charger soon.")
    }

    // MARK: Bluetooth

    /// The devices that were connected at the last look, by address.
    private var connected: [String: DeviceBatteries.Device]?
    private var look: Task<Void, Never>?
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var audioListener: AudioObjectPropertyListenerBlock?
    private static var audioDevices = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    /// Being told about Bluetooth itself needs a permission. Headphones, keyboards, mice and game controllers also show up
    /// as audio or input devices, and that is free to know. So whenever those change, the Bluetooth list is compared.
    func updateBluetooth() {
        if settings.bluetoothAlerts, port == nil {
            lookForChanges(after: 0)
            watchInputDevices()
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.lookForChanges(after: 2) }
            }
            audioListener = listener
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.audioDevices, .main, listener)
        } else if !settings.bluetoothAlerts, let port {
            look?.cancel()
            connected = nil
            iterators.forEach { IOObjectRelease($0) }
            iterators = []
            IONotificationPortDestroy(port)
            self.port = nil
            if let audioListener { AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.audioDevices, .main, audioListener) }
            audioListener = nil
        }
    }

    private func watchInputDevices() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        let changed: IOServiceMatchingCallback = { context, iterator in
            DeviceAlerts.drain(iterator)
            guard let context else { return }
            let alerts = Unmanaged<DeviceAlerts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { alerts.lookForChanges(after: 2) }
        }
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            guard IOServiceAddMatchingNotification(
                port, kind, IOServiceMatching(kIOHIDDeviceKey), changed, Unmanaged.passUnretained(self).toOpaque(), &iterator
            ) == KERN_SUCCESS else { continue }
            // It only tells about new ones after the present ones were taken out.
            Self.drain(iterator)
            iterators.append(iterator)
        }
    }

    nonisolated private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    /// One device causes several changes, and its battery level comes a moment later: waits until it is quiet.
    private func lookForChanges(after seconds: Double) {
        look?.cancel()
        look = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .utility) { DeviceBatteries.connected() }.value
            guard let self, let found, !Task.isCancelled else { return }
            let now = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let before = self.connected
            self.connected = now
            guard let before else { return }
            Self.bluetoothAlerts(from: before, to: now).forEach(self.alerts.post)
        }
    }

    static func bluetoothAlerts(from before: [String: DeviceBatteries.Device], to now: [String: DeviceBatteries.Device]) -> [IslandAlert] {
        let new = now.values.filter { before[$0.id] == nil }.sorted { $0.name < $1.name }.map { device in
            let levels = device.levels.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: " · ")
            return IslandAlert(symbol: device.symbol, tint: .blue, title: device.name, detail: levels.isEmpty ? "Connected" : "Connected · " + levels)
        }
        let gone = before.values.filter { now[$0.id] == nil }.sorted { $0.name < $1.name }.map {
            IslandAlert(symbol: "dot.radiowaves.left.and.right", tint: .gray, title: $0.name, detail: "Disconnected")
        }
        return new + gone
    }
}
