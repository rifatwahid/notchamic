import AppKit
import CoreBluetooth
import IOBluetooth
import IOKit.ps
import SwiftUI

/// Alerts for the charger, a low battery and Bluetooth devices that come and go.
/// Everything here is told by macOS; nothing is polled.
@MainActor
final class DeviceAlerts: NSObject {
    private let alerts: AlertCenter
    private let settings = Settings.shared

    init(alerts: AlertCenter) {
        self.alerts = alerts
        super.init()
    }

    func start() {
        startPower()
        updateBluetooth()
    }

    // MARK: Power

    private struct Power: Equatable {
        var percent: Int
        var pluggedIn: Bool
    }

    private static let lowLevels = [20, 10, 5]
    private var power: Power?

    private func startPower() {
        power = Self.readPower()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let alerts = Unmanaged<DeviceAlerts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { alerts.powerChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func powerChanged() {
        guard let now = Self.readPower() else { return }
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

    private static func readPower() -> Power? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = values[kIOPSCurrentCapacityKey] as? Int,
                  let full = values[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return Power(percent: capacity * 100 / full, pluggedIn: values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    // MARK: Bluetooth

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    /// Devices that are already connected are reported right after registering.
    private var quietUntil = Date.distantPast

    /// Asks for Bluetooth access and tells when it is known. See `updateBluetooth`.
    private var access: CBCentralManager?

    /// macOS asks for Bluetooth access the first time, so this only runs while it is wanted.
    /// IOBluetooth blocks the main thread until that question is answered, so CoreBluetooth
    /// asks it first, and `centralManagerDidUpdateState` comes back here with the answer.
    func updateBluetooth() {
        if settings.bluetoothAlerts, connectNotification == nil {
            guard CBCentralManager.authorization == .allowedAlways else {
                if CBCentralManager.authorization == .notDetermined, access == nil {
                    access = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
                }
                return
            }
            access = nil
            quietUntil = Date().addingTimeInterval(4)
            connectNotification = IOBluetoothDevice.register(
                forConnectNotifications: self, selector: #selector(connected(_:device:))
            )
        } else if !settings.bluetoothAlerts {
            connectNotification?.unregister()
            connectNotification = nil
            disconnectNotifications.values.forEach { $0.unregister() }
            disconnectNotifications = [:]
        }
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let key = device.addressString ?? device.nameOrAddress ?? ""
        disconnectNotifications[key]?.unregister()
        disconnectNotifications[key] = device.register(
            forDisconnectNotification: self, selector: #selector(disconnected(_:device:))
        )
        guard Date() >= quietUntil, let name = device.name, !name.isEmpty else { return }
        // The battery levels arrive a moment after the connection.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let found = await Task.detached(priority: .utility) { DeviceBatteries.read() }.value.first { $0.name == name }
            let levels = found?.levels.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: " · ")
            self?.alerts.post(IslandAlert(
                symbol: found?.symbol ?? "dot.radiowaves.left.and.right", tint: .blue,
                title: name, detail: levels.map { "Connected · " + $0 } ?? "Connected"
            ))
        }
    }

    @objc private func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        disconnectNotifications[device.addressString ?? device.nameOrAddress ?? ""] = nil
        guard Date() >= quietUntil, let name = device.name, !name.isEmpty else { return }
        alerts.post(IslandAlert(symbol: "dot.radiowaves.left.and.right", tint: .gray, title: name, detail: "Disconnected"))
    }
}

extension DeviceAlerts: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Runs on the main queue, as asked for above.
        MainActor.assumeIsolated { updateBluetooth() }
    }
}
