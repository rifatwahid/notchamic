import Foundation

/// What macOS itself lists as now playing, in any app and on any website: what Control Center shows. Needs no permission.
///
/// This is the private MediaRemote framework. Since macOS 15.4 it only answers Apple's own programs, so the request runs
/// inside `/usr/bin/osascript`. Before that it answers Notchamic itself, see `MediaRemote`.
/// A macOS version may not have it or break it: callers must cope with `.unavailable`.
/// Blocking (50 to 100 ms): call it off the main thread.
enum NowPlaying {
    struct Track: Decodable, Sendable {
        /// The app that plays, and the app it works for (a browser's media helper).
        var app: String?
        var parent: String?
        /// The name to show, such as "Spotify" or "Safari".
        var name: String?
        var playing: Bool
        /// As macOS has it. Empty for a page without a title and in private windows.
        var title: String
        var artist: String
        var duration: Double
        var position: Double
        /// Seconds since it was last played, paused or moved.
        var age: Double
        /// A stream without an end, such as web radio.
        var live = false
        /// The numbers of the commands that the app or page takes. Nothing if macOS doesn't tell.
        var commands: [Int]?

        var bundleID: String { parent ?? app ?? "" }

        /// Safari and other WebKit browsers keep back the browser and the title for private windows.
        var isPrivatePage: Bool { parent == nil && app?.hasPrefix("com.apple.WebKit") == true }

        /// The title to show. Nothing if there is not even an app to name.
        var shownTitle: String? {
            if !title.isEmpty { return title }
            // The words Chromium browsers use for their private windows.
            if isPrivatePage { return "A site is playing media" }
            return name.flatMap { $0.isEmpty ? nil : $0 }
        }

        func takes(_ command: Command) -> Bool { commands?.contains(command.rawValue) ?? true }
    }

    enum Answer: Sendable {
        case track(Track)
        case nothing
        case unavailable
    }

    enum Command: Int {
        case playPause = 2, next = 4, previous = 5, seek = 24
    }

    static func read() -> Answer {
        if MediaRemote.answersUs { return MediaRemote.read() }
        return run(["read"]).map(answer) ?? .unavailable
    }

    /// Reads what the script returned.
    static func answer(from output: String) -> Answer {
        if output.isEmpty { return .nothing }
        guard let track = try? JSONDecoder().decode(Track.self, from: Data(output.utf8)) else { return .unavailable }
        return track.shownTitle == nil ? .nothing : .track(track)
    }

    /// The cover of the track called `title`. Nothing if another one plays by now.
    static func cover(of title: String) -> Data? {
        if MediaRemote.answersUs { return MediaRemote.cover(of: title) }
        return run(["cover", title]).flatMap { $0.isEmpty ? nil : Data(base64Encoded: $0) }
    }

    /// Controls whatever is playing, but only if it still belongs to `bundleID`.
    static func send(_ command: Command, to bundleID: String) {
        if MediaRemote.answersUs { return MediaRemote.send(command, to: bundleID) }
        _ = run(["send", bundleID, String(command.rawValue)])
    }

    static func seek(to seconds: Double, in bundleID: String) {
        if MediaRemote.answersUs { return MediaRemote.send(.seek, to: bundleID, position: seconds) }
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
        // Asking for what isn't there gives nothing, which would look like silence. An error ends osascript with a failure.
        if (missing(request) || !request.respondsToSelector('localNowPlayingPlayerPath') || !request.respondsToSelector('localNowPlayingItem'))
            throw new Error('not on this macOS');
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
        // Streams have an endless length, which JSON has no word for.
        const finite = n => isFinite(n) ? n : 0;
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

        const playing = !!request.localIsPlaying, length = number('Duration'), duration = finite(length), stamp = value('Timestamp');
        // The position was noted at `Timestamp` and has moved on since.
        const age = stamp ? Math.max($.NSDate.date.timeIntervalSince1970 - stamp.timeIntervalSince1970, 0) : 0;
        let position = number('ElapsedTime') + (playing ? age * number('PlaybackRate') : 0);
        if (duration > 0) position = Math.min(position, duration);
        const supported = request.respondsToSelector('localSupportedCommands') ? request.localSupportedCommands : null;
        const commands = missing(supported) ? null : [];
        for (let i = 0; commands && i < supported.count; i++) {
            const command = supported.objectAtIndex(i);
            if (command.isEnabled) commands.push(Number(command.command));
        }
        return JSON.stringify({
            app: app, parent: parent, name: ObjC.unwrap(client.displayName) || null, playing: playing,
            title: text('Title'), artist: text('Artist'), duration: duration, position: Math.max(finite(position), 0), age: finite(age),
            live: length === Infinity || number('IsAlwaysLive') > 0, commands: commands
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
