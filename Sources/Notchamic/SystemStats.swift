import Darwin
import Foundation

/// CPU, memory, disk and network figures, sampled once a second while visible.
@MainActor
final class SystemStats: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memoryUsed: Double = 0
    @Published private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var diskUsed: Double = 0
    @Published private(set) var diskTotal: Double = 0
    @Published private(set) var downloadRate: Double = 0
    @Published private(set) var uploadRate: Double = 0

    private var timer: Timer?
    private var diskSampled = Date.distantPast
    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var lastNet: (down: UInt64, up: UInt64, at: Date)?

    func setActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        lastTicks = nil
        lastNet = nil
        guard active else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        // Asking for the free space can be slow, and it hardly changes.
        if Date().timeIntervalSince(diskSampled) > 30 { sampleDisk() }
        sampleNetwork()
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let now = (user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
        defer { lastTicks = now }
        guard let last = lastTicks else { return }

        let user = Double(now.user &- last.user), system = Double(now.system &- last.system)
        let idle = Double(now.idle &- last.idle), nice = Double(now.nice &- last.nice)
        let total = user + system + idle + nice
        if total > 0 { cpu = (user + system + nice) / total }
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(sysconf(_SC_PAGESIZE))
        memoryUsed = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * page
    }

    private func sampleDisk() {
        diskSampled = Date()
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let free = values.volumeAvailableCapacityForImportantUsage else { return }
        diskTotal = Double(total)
        diskUsed = Double(total) - Double(free)
    }

    private func sampleNetwork() {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return }
        defer { freeifaddrs(pointer) }

        var down: UInt64 = 0, up: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = cursor?.pointee {
            defer { cursor = interface.ifa_next }
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: interface.ifa_name).hasPrefix("en"),
                  let data = interface.ifa_data else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(counters.ifi_ibytes)
            up += UInt64(counters.ifi_obytes)
        }

        let now = Date()
        defer { lastNet = (down, up, now) }
        guard let last = lastNet else { return }
        let seconds = now.timeIntervalSince(last.at)
        guard seconds > 0, down >= last.down, up >= last.up else { return }
        downloadRate = Double(down - last.down) / seconds
        uploadRate = Double(up - last.up) / seconds
    }
}
