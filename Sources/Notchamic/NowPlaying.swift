import Foundation

/// What macOS itself lists as now playing, in any app: the track that Control Center shows. Needs no permission.
///
/// This is the private MediaRemote framework. macOS only answers Apple's own programs, so the request runs inside
/// `/usr/bin/osascript`. A macOS version may not have it or break it: callers must cope with `.unavailable`.
/// Blocking (50 to 100 ms): call it off the main thread.
enum NowPlaying {
    struct Track: Decodable, Sendable {
        /// The app that plays, and the app it works for (a browser's media helper).
        var app: String?
        var parent: String?
        /// The name to show, such as "Spotify" or "Safari".
        var name: String?
        var playing: Bool
        var title: String
        var artist: String
        var duration: Double
        var position: Double
        /// Seconds since it was last played, paused or moved.
        var age: Double

        var bundleID: String { parent ?? app ?? "" }
    }

    enum Answer: Sendable {
        case track(Track)
        case nothing
        case unavailable
    }

    enum Command: Int {
        case playPause = 2, next = 4, previous = 5
    }

    static func read() -> Answer {
        guard let output = run(["read"]) else { return .unavailable }
        guard let track = try? JSONDecoder().decode(Track.self, from: Data(output.utf8)), !track.title.isEmpty else { return .nothing }
        return .track(track)
    }

    /// The cover of the track called `title`. Nothing if another one plays by now.
    static func cover(of title: String) -> Data? {
        run(["cover", title]).flatMap { $0.isEmpty ? nil : Data(base64Encoded: $0) }
    }

    /// Controls whatever is playing, but only if it still belongs to `bundleID`.
    static func send(_ command: Command, to bundleID: String) {
        _ = run(["send", bundleID, String(command.rawValue)])
    }

    static func seek(to seconds: Double, in bundleID: String) {
        _ = run(["seek", bundleID, String(seconds)])
    }

    private static let script = """
    ObjC.import('Foundation');
    function run(argv) {
        const missing = object => !object || !object.isNil || object.isNil();
        const wait = seconds => $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(seconds));
        const named = name => $.NSClassFromString(name);
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
        const request = named('MRNowPlayingRequest');
        // Throws on a macOS without it, which ends osascript with an error.
        const path = request.localNowPlayingPlayerPath;
        const item = request.localNowPlayingItem;
        if (missing(path) || missing(item) || missing(path.client) || missing(item.nowPlayingInfo)) return '';
        const client = path.client, info = item.nowPlayingInfo;
        const app = ObjC.unwrap(client.bundleIdentifier) || null;
        const parent = ObjC.unwrap(client.parentApplicationBundleIdentifier) || null;
        const value = name => {
            const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + name);
            return v.isNil() ? null : v;
        };
        const number = name => { const v = value(name); return v ? Number(ObjC.unwrap(v)) || 0 : 0; };
        const text = name => { const v = value(name); return v ? String(ObjC.unwrap(v)) : ''; };

        if (argv[0] === 'send' || argv[0] === 'seek') {
            if (argv[1] !== app && argv[1] !== parent) return '';
            ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
            // 24 is "seek to playback position".
            if (argv[0] === 'seek') $.MRMediaRemoteSendCommand(24, $({ kMRMediaRemoteOptionPlaybackPosition: Number(argv[2]) }));
            else $.MRMediaRemoteSendCommand(Number(argv[2]), $({}));
            wait(0.15);
            return '';
        }

        if (argv[0] === 'cover') {
            if (text('Title') !== argv[1]) return '';
            const setup = named('MRNowPlayingControllerConfiguration').alloc
                .initWithDestination(named('MRDestination').alloc.initWithPlayerPath(path));
            const queue = named('MRPlaybackQueueRequest').defaultPlaybackQueueRequestWithRange($.NSMakeRange(0, 1));
            queue.artworkWidth = 320;
            queue.artworkHeight = 320;
            setup.requestPlaybackQueue = true;
            setup.playbackQueueRequest = queue;
            const controller = named('MRNowPlayingController').alloc.initWithConfiguration(setup);
            controller.beginLoadingUpdates;
            for (let i = 0; i < 30; i++) {
                wait(0.03);
                const response = controller.response;
                if (missing(response) || missing(response.playbackQueue)) continue;
                const items = response.playbackQueue.contentItems;
                if (missing(items) || items.count < 1) continue;
                const artwork = items.objectAtIndex(0).artwork;
                if (missing(artwork) || missing(artwork.imageData) || artwork.imageData.length > 5000000) continue;
                return ObjC.unwrap(artwork.imageData.base64EncodedStringWithOptions(0));
            }
            return '';
        }

        const playing = !!request.localIsPlaying, duration = number('Duration'), stamp = value('Timestamp');
        // The position was noted at `Timestamp` and has moved on since.
        const age = stamp ? Math.max($.NSDate.date.timeIntervalSince1970 - stamp.timeIntervalSince1970, 0) : 0;
        let position = number('ElapsedTime') + (playing ? age * number('PlaybackRate') : 0);
        if (duration > 0) position = Math.min(position, duration);
        return JSON.stringify({
            app: app, parent: parent, name: ObjC.unwrap(client.displayName) || null, playing: playing,
            title: text('Title'), artist: text('Artist'), duration: duration, position: Math.max(position, 0), age: age
        });
    }
    """

    /// What the script returned, or nothing if it failed.
    private static func run(_ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
