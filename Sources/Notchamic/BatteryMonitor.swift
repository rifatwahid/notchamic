import Foundation
import IOKit.ps

/// The Mac's own battery.
struct Power {
    let percent: Int
    let pluggedIn: Bool
    let charging: Bool

    /// Nothing on a Mac without a battery. A connected UPS does not count.
    static func read() -> Power? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = values[kIOPSCurrentCapacityKey] as? Int,
                  let full = values[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return Power(
                percent: capacity * 100 / full,
                pluggedIn: values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                charging: values[kIOPSIsChargingKey] as? Bool ?? false
            )
        }
        return nil
    }
}

/// The battery in the hub's header.
@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var isCharging = false

    func refresh() {
        let power = Power.read()
        percent = power?.percent
        isCharging = power?.charging ?? false
    }
}
