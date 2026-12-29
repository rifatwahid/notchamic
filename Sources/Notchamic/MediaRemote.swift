import Foundation

/// Asks macOS directly what is playing, for macOS 14.0 to 15.3. Later ones answer only Apple's own programs, see `NowPlaying`.
/// Blocking: call it off the main thread.
enum MediaRemote {
    static let answersUs: Bool = {
        if #available(macOS 15.4, *) { return false }
        return functions != nil
    }()

    static func read() -> NowPlaying.Answer {
        guard let functions else { return .unavailable }
        guard let info = info(), let client = client() else { return .nothing }
        let isPlaying = wait { done in functions.isPlaying(replies) { done($0) } } ?? false
        let track = track(info: info, client: client, isPlaying: isPlaying, now: Date())
        return track.shownTitle == nil ? .nothing : .track(track)
    }

    static func cover(of title: String) -> Data? {
        guard let info = info(), info[key("Title")] as? String == title else { return nil }
        return info[key("ArtworkData")] as? Data
    }

    static func send(_ command: NowPlaying.Command, to bundleID: String, position: Double? = nil) {
        guard let functions, let client = client(), bundleID == client.app || bundleID == client.parent else { return }
        let options = position.map { ["kMRMediaRemoteOptionPlaybackPosition": $0] } ?? [:]
        _ = functions.send(Int32(command.rawValue), options as NSDictionary)
    }

    struct Client {
        var app: String?
        var parent: String?
        var name: String?
    }

    static func track(info: [String: Any], client: Client, isPlaying: Bool, now: Date) -> NowPlaying.Track {
        func number(_ name: String) -> Double { (info[key(name)] as? NSNumber)?.doubleValue ?? 0 }
        func text(_ name: String) -> String { info[key(name)] as? String ?? "" }
        // Streams have an endless length.
        let length = number("Duration"), duration = length.isFinite ? length : 0
        // The position was noted at `Timestamp` and has moved on since.
        let age = (info[key("Timestamp")] as? Date).map { max(now.timeIntervalSince($0), 0) } ?? 0
        var position = number("ElapsedTime") + (isPlaying ? age * number("PlaybackRate") : 0)
        if duration > 0 { position = min(position, duration) }
        return NowPlaying.Track(
            app: client.app, parent: client.parent, name: client.name, playing: isPlaying, title: text("Title"), artist: text("Artist"),
            duration: duration, position: position.isFinite ? max(position, 0) : 0, age: age,
            live: length == .infinity || number("IsAlwaysLive") > 0
        )
    }

    static func key(_ name: String) -> String { "kMRMediaRemoteNowPlayingInfo" + name }

    // MARK: The framework

    private typealias Info = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
    private typealias Player = @convention(c) (DispatchQueue, @escaping @convention(block) (NSObject?) -> Void) -> Void
    private typealias IsPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
    private typealias Send = @convention(c) (Int32, NSDictionary) -> Bool

    private struct Functions: @unchecked Sendable {
        let info: Info
        let client: Player
        let isPlaying: IsPlaying
        let send: Send
    }

    private static let functions: Functions? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let info = dlsym(library, "MRMediaRemoteGetNowPlayingInfo"),
              let client = dlsym(library, "MRMediaRemoteGetNowPlayingClient"),
              let isPlaying = dlsym(library, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"),
              let send = dlsym(library, "MRMediaRemoteSendCommand") else { return nil }
        return Functions(
            info: unsafeBitCast(info, to: Info.self),
            client: unsafeBitCast(client, to: Player.self),
            isPlaying: unsafeBitCast(isPlaying, to: IsPlaying.self),
            send: unsafeBitCast(send, to: Send.self)
        )
    }()

    private static let replies = DispatchQueue(label: "notchamic.mediaremote")

    private static func info() -> [String: Any]? {
        wait { done in functions?.info(replies) { done($0 as? [String: Any]) } } ?? nil
    }

    private static func client() -> Client? {
        wait { done in
            functions?.client(replies) { client in
                func text(_ name: String) -> String? {
                    guard let client, client.responds(to: NSSelectorFromString(name)) else { return nil }
                    return client.value(forKey: name) as? String
                }
                done(client == nil ? nil : Client(
                    app: text("bundleIdentifier"), parent: text("parentApplicationBundleIdentifier"), name: text("displayName")
                ))
            }
        } ?? nil
    }

    private final class Box<T>: @unchecked Sendable { var value: T? }

    /// Waits up to a second for the answer.
    private static func wait<T>(_ ask: (@escaping (T) -> Void) -> Void) -> T? {
        let box = Box<T>(), answered = DispatchSemaphore(value: 0)
        ask { box.value = $0; answered.signal() }
        return answered.wait(timeout: .now() + 1) == .success ? box.value : nil
    }
}
