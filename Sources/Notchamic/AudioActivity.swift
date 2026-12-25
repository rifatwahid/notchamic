import CoreAudio
import Foundation

/// Asks Core Audio which processes are playing sound right now. Needs no permission.
enum AudioActivity {
    /// True when the app `pid`, or a helper process working for it, is playing sound.
    /// WebKit browsers play through a separate `com.apple.WebKit.GPU` process.
    static func isPlaying(pid: pid_t) -> Bool {
        processObjects().contains { object in
            guard value(of: object, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0 else { return false }
            let owner = value(of: object, kAudioProcessPropertyPID, default: pid_t(0))
            return owner == pid || responsiblePID(for: owner) == pid
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func processObjects() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var property = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func value<T: FixedWidthInteger>(of object: AudioObjectID, _ selector: AudioObjectPropertySelector, default fallback: T) -> T {
        var property = address(selector)
        var result = fallback
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &result) == noErr ? result : fallback
    }

    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t

    /// The app a helper works for. There is no public API for this, so the function is looked
    /// up at run time; without it only sound played by the app itself is recognised.
    private static let responsible: ResponsibleFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        responsible.map { $0(pid) }
    }
}
