import Foundation

/// What macOS itself lists as now playing (the track shown in Control Center).
///
/// This is the private MediaRemote framework. macOS only answers Apple's own programs, so the
/// request runs inside `/usr/bin/osascript`. A macOS update may break it; callers must cope
/// with `nil`. Blocking (about 50 ms): call it off the main thread.
enum NowPlaying {
    struct Track: Decodable, Sendable {
        /// The app that plays, and the app it works for (a browser's media helper).
        var app: String?
        var parent: String?
        var playing: Bool
        var title: String
        var artist: String
        var duration: Double
        var position: Double

        func belongs(to bundleID: String) -> Bool { app == bundleID || parent == bundleID }
    }

    static func read() -> Track? {
        guard let output = run(["read"]), let data = output.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Track.self, from: data)
    }

    /// Moves the playhead of whatever is playing, but only if it belongs to `bundleID`.
    static func seek(to seconds: Double, in bundleID: String) {
        _ = run(["seek", String(seconds), bundleID])
    }

    private static let script = """
    ObjC.import('Foundation');
    function run(argv) {
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
        const request = $.NSClassFromString('MRNowPlayingRequest');
        const client = request.localNowPlayingPlayerPath.client;
        const app = ObjC.unwrap(client.bundleIdentifier) || null;
        const parent = ObjC.unwrap(client.parentApplicationBundleIdentifier) || null;
        if (argv[0] === 'seek') {
            if (argv[2] !== app && argv[2] !== parent) return '';
            ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
            // 24 is "seek to playback position".
            $.MRMediaRemoteSendCommand(24, $({ kMRMediaRemoteOptionPlaybackPosition: Number(argv[1]) }));
            $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.15));
            return '';
        }
        const info = request.localNowPlayingItem.nowPlayingInfo;
        const value = name => {
            const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + name);
            return v.isNil() ? null : v;
        };
        const number = name => { const v = value(name); return v ? Number(ObjC.unwrap(v)) || 0 : 0; };
        const text = name => { const v = value(name); return v ? String(ObjC.unwrap(v)) : ''; };
        const playing = !!request.localIsPlaying;
        const duration = number('Duration');
        // The position was noted at `Timestamp` and has moved on since.
        let position = number('ElapsedTime');
        const stamp = value('Timestamp');
        if (playing && stamp) {
            position += ($.NSDate.date.timeIntervalSince1970 - stamp.timeIntervalSince1970) * number('PlaybackRate');
        }
        if (duration > 0) position = Math.min(position, duration);
        return JSON.stringify({
            app: app, parent: parent, playing: playing, title: text('Title'), artist: text('Artist'),
            duration: duration, position: Math.max(position, 0)
        });
    }
    """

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
