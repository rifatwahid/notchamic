import AppKit
import SwiftUI

/// Now-playing and transport controls for Spotify, Apple Music and YouTube Music.
///
/// Spotify and Music are driven by AppleScript. YouTube Music has no desktop API, so it
/// is read from its tab (or installed web app) in a Chromium browser or Orion: AppleScript
/// finds the tab and runs a small script in it. Chromium needs its "Allow JavaScript from
/// Apple Events" option for that; without it only the title and media keys are available.
///
/// Nothing is launched: apps and browsers are only asked when they are already running.
@MainActor
final class MusicController: ObservableObject {
    struct Browser: Hashable, Sendable {
        let name: String
        let bundleID: String
        /// Orion uses Safari's scripting terms ("do JavaScript", "name of tab").
        var usesSafariTerms = false

        /// AppleScript that runs `javascript` (already escaped) in the tab held by `tab`.
        func execute(_ javascript: String, in tab: String) -> String {
            usesSafariTerms
                ? "do JavaScript \"\(javascript)\" in \(tab)"
                : "execute \(tab) javascript \"\(javascript)\""
        }

        var titleProperty: String { usesSafariTerms ? "name" : "title" }

        /// How to let Notchamic read the page, shown when the browser refuses.
        var scriptingHelp: String {
            let menu = usesSafariTerms ? "Develop" : "View ▸ Developer"
            return "Turn on \(menu) ▸ Allow JavaScript from Apple Events in \(name)"
        }
    }

    enum Source: Hashable, Sendable {
        case spotify
        case music
        case youtube(Browser)

        var label: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Apple Music"
            case .youtube: return "YouTube Music"
            }
        }

        var appName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            case .youtube(let browser): return browser.name
            }
        }

        var bundleID: String {
            switch self {
            case .spotify: return "com.spotify.client"
            case .music: return "com.apple.Music"
            case .youtube(let browser): return browser.bundleID
            }
        }

        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    }

    nonisolated static let browsers = [
        Browser(name: "Google Chrome Canary", bundleID: "com.google.Chrome.canary"),
        Browser(name: "Google Chrome Dev", bundleID: "com.google.Chrome.dev"),
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome"),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser"),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac"),
        Browser(name: "Orion", bundleID: "com.kagi.kagimacOS", usesSafariTerms: true),
    ]

    @Published private(set) var source: Source?
    /// "YouTube Music", "YouTube", "Spotify"... as shown on the card.
    @Published private(set) var sourceLabel = ""
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var automationDenied = false
    @Published private(set) var hint: String?
    /// Seconds into the track and total length; 0 when unknown.
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0

    private var timer: Timer?
    /// While the user drags the scrubber, polls must not move the playhead back.
    private var scrubHoldUntil = Date.distantPast
    /// What the play button was just used for, until the browser's sound catches up.
    private var expectedPlaying: (value: Bool, until: Date)?
    private var artworkKey = ""
    private var isPolling = false
    private let queue = DispatchQueue(label: "notchamic.music")

    func setActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        guard active else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    // MARK: Controls

    enum Command { case playPause, next, previous }

    func playPause() {
        // Core Audio reports a pause in Orion only after about 8 seconds, so show it at once.
        if case .youtube(let browser) = source, browser.usesSafariTerms, duration == 0 {
            expectedPlaying = (!isPlaying, Date().addingTimeInterval(12))
            isPlaying.toggle()
        }
        send(.playPause)
    }
    func next() { send(.next) }
    func previous() { send(.previous) }

    /// Moves the playhead to `fraction` (0...1) of the track. Call with `commit: false`
    /// while dragging and `commit: true` when the pointer is released.
    func scrub(to fraction: Double, commit: Bool) {
        guard duration > 0, let source else { return }
        let seconds = min(max(fraction, 0), 1) * duration
        position = seconds
        scrubHoldUntil = Date().addingTimeInterval(1.5)
        guard commit else { return }
        queue.async {
            Self.seek(to: seconds, on: source)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                MainActor.assumeIsolated { self?.poll() }
            }
        }
    }

    /// Jumps forward or back by `seconds` within the current track.
    func skip(by seconds: Double) {
        guard duration > 0 else { return }
        scrub(to: (position + seconds) / duration, commit: true)
    }

    nonisolated private static func seek(to seconds: Double, on source: Source) {
        let value = String(format: "%.1f", seconds)
        switch source {
        case .spotify, .music:
            _ = run("tell application \"\(source.appName)\" to set player position to \(value)")
        case .youtube(let browser):
            let result = runInYouTubeTab(browser: browser, javascript: "var v=document.querySelector('video');if(v){v.currentTime=\(value)}")
            if browser.usesSafariTerms, result == nil || result?.hasPrefix("ERR:") == true {
                NowPlaying.seek(to: seconds, in: browser.bundleID)
            }
        }
    }

    private func send(_ command: Command) {
        guard let source else { return }
        queue.async {
            Self.perform(command, on: source)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                MainActor.assumeIsolated { self?.poll() }
            }
        }
    }

    nonisolated private static func perform(_ command: Command, on source: Source) {
        switch source {
        case .spotify, .music:
            let verb: String
            switch command {
            case .playPause: verb = "playpause"
            case .next: verb = "next track"
            case .previous: verb = "previous track"
            }
            _ = run("tell application \"\(source.appName)\" to \(verb)")
        case .youtube(let browser):
            let js: String
            switch command {
            case .playPause:
                js = "var b=document.querySelector('ytmusic-player-bar .play-pause-button');if(b){b.click()}else{var v=document.querySelector('video');if(v){v.paused?v.play():v.pause()}}"
            case .next:
                js = "var b=document.querySelector('ytmusic-player-bar .next-button')||document.querySelector('.ytp-next-button');if(b){b.click()}"
            case .previous:
                js = "var b=document.querySelector('ytmusic-player-bar .previous-button')||document.querySelector('.ytp-prev-button');if(b){b.click()}else{var v=document.querySelector('video');if(v){v.currentTime=0}}"
            }
            let result = runInYouTubeTab(browser: browser, javascript: js)
            // No tab access: fall back to the system media keys.
            if result == nil || result?.hasPrefix("ERR:") == true {
                sendMediaKey(command)
            }
        }
    }

    nonisolated private static func sendMediaKey(_ command: Command) {
        let key: Int
        switch command {
        case .playPause: key = 16 // NX_KEYTYPE_PLAY
        case .next: key = 17 // NX_KEYTYPE_NEXT
        case .previous: key = 18 // NX_KEYTYPE_PREVIOUS
        }
        for down in [true, false] {
            let flags: Int = (down ? 0xA : 0xB) << 8
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (key << 16) | flags, data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Debug only: what does each browser report? Logs window/tab counts and YouTube hosts.
    func debugDumpTabs() {
        queue.async {
            for browser in Self.browsers where Source.youtube(browser).isRunning {
                let script = """
                tell application "\(browser.name)"
                    set out to "windows=" & (count of windows)
                    repeat with w in windows
                        set out to out & " | " & (id of w) & ":" & (count of tabs of w)
                        repeat with t in tabs of w
                            if URL of t contains "youtube" then set out to out & " [" & (URL of t) & "]"
                        end repeat
                    end repeat
                    return out
                end tell
                """
                let outcome = Self.run(script)
                DebugLog.write("tabs \(browser.name): \(outcome.text ?? "nil") denied=\(outcome.denied)")
            }
        }
    }

    // MARK: Polling

    private struct Reading: Sendable {
        var source: Source?
        var info: [String] = []
        var candidate: Source?
        var denied = false
        var hint: String?
        var label: String?
    }

    private func poll() {
        guard !isPolling else { return }
        isPolling = true
        queue.async {
            let reading = Self.readAll()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.apply(reading) }
            }
        }
    }

    private func apply(_ reading: Reading) {
        isPolling = false
        automationDenied = reading.denied && reading.source == nil
        hint = reading.hint

        guard let source = reading.source else {
            expectedPlaying = nil
            self.source = reading.candidate
            sourceLabel = ""
            title = ""
            artist = ""
            position = 0
            duration = 0
            isPlaying = false
            artwork = nil
            artworkKey = ""
            return
        }

        let info = reading.info
        self.source = source
        sourceLabel = reading.label ?? source.label
        isPlaying = info[0] == "playing"
        if let expected = expectedPlaying {
            if expected.value == isPlaying || Date() >= expected.until || duration > 0 {
                expectedPlaying = nil
            } else {
                isPlaying = expected.value
            }
        }
        title = info[1]
        artist = info[2]
        if Date() >= scrubHoldUntil { position = Self.number(info[4]) }
        duration = Self.number(info[5])

        let key = "\(source.label)|\(info[1])|\(info[2])|\(info[3])"
        if key != artworkKey {
            artworkKey = key
            artwork = nil
            loadArtwork(for: source, url: info[3], key: key)
        }
    }

    /// Prefers whichever source is actually playing, then one that merely has a track loaded.
    nonisolated private static func readAll() -> Reading {
        var sources: [Source] = [.spotify, .music]
        sources += browsers.map { .youtube($0) }
        var reading = Reading()

        DebugLog.write("music poll running=\(sources.filter(\.isRunning).map(\.label))")
        var fallbackHint: String?
        for source in sources where source.isRunning {
            reading.candidate = reading.candidate ?? source
            let result = readState(of: source)
            if result.denied { reading.denied = true }
            guard let info = result.info else {
                if fallbackHint == nil { fallbackHint = result.hint }
                continue
            }
            if reading.source == nil || info[0] == "playing" {
                reading.source = source
                reading.info = info
                reading.label = info.count > 6 ? info[6] : nil
                // The hint belongs to the browser that is actually shown.
                reading.hint = result.hint
            }
            if info[0] == "playing" { break }
        }
        if reading.source == nil { reading.hint = fallbackHint }
        return reading
    }

    nonisolated private static func readState(of source: Source) -> (info: [String]?, denied: Bool, hint: String?) {
        switch source {
        case .spotify:
            let script = """
            tell application "Spotify"
                if player state is stopped then return "stopped\\n\\n\\n\\n0\\n0"
                return (player state as string) & "\\n" & (name of current track) & "\\n" & (artist of current track) & "\\n" & (artwork url of current track) & "\\n" & (player position as string) & "\\n" & (((duration of current track) / 1000) as string)
            end tell
            """
            return parse(run(script))
        case .music:
            let script = """
            tell application "Music"
                if player state is stopped then return "stopped\\n\\n\\n\\n0\\n0"
                return (player state as string) & "\\n" & (name of current track) & "\\n" & (artist of current track) & "\\n" & "" & "\\n" & (player position as string) & "\\n" & (duration of current track as string)
            end tell
            """
            var parsed = parse(run(script))
            // Apple Music artwork comes as raw data, so fetch it here and keep it in the info.
            if parsed.info != nil, parsed.info?[1].isEmpty == false {
                parsed.info?[3] = "music-artwork"
            }
            return parsed
        case .youtube(let browser):
            return readYouTube(in: browser)
        }
    }

    nonisolated private static func parse(_ outcome: ScriptOutcome) -> (info: [String]?, denied: Bool, hint: String?) {
        guard let output = outcome.text else { return (nil, outcome.denied, nil) }
        var parts = output.components(separatedBy: "\n")
        while parts.count < 6 { parts.append("0") }
        return (parts, false, nil)
    }

    nonisolated private static let readJavaScript = """
    (function(){var m=navigator.mediaSession&&navigator.mediaSession.metadata;var v=document.querySelector('video');var a='';if(m&&m.artwork&&m.artwork.length){a=m.artwork[m.artwork.length-1].src}return JSON.stringify({t:m?m.title:'',a:m?m.artist:'',i:a,h:location.hostname,p:v?!v.paused:false,c:v?v.currentTime:0,d:(v&&isFinite(v.duration))?v.duration:0})})()
    """

    /// Title of the last YouTube track seen playing. Only touched on the music queue.
    nonisolated(unsafe) private static var lastYouTubeTitle = ""

    nonisolated private static func readYouTube(in browser: Browser) -> (info: [String]?, denied: Bool, hint: String?) {
        // Orion often runs without page scripting; macOS then knows the track and its position.
        // Asked first, because the title also picks the right tab when several are open.
        var track: NowPlaying.Track?
        if browser.usesSafariTerms {
            track = NowPlaying.read().flatMap { $0.belongs(to: browser.bundleID) && !$0.title.isEmpty ? $0 : nil }
            if let track, track.playing { lastYouTubeTitle = track.title }
        }
        let outcome = runInYouTubeTabOutcome(browser: browser, javascript: readJavaScript, preferTitle: lastYouTubeTitle)
        DebugLog.write("youtube \(browser.name): denied=\(outcome.denied) text=\(String((outcome.text ?? "nil").prefix(160)))")
        if outcome.denied { return (nil, true, nil) }
        guard let text = outcome.text, text != "NOTAB" else { return (nil, false, nil) }

        if text.hasPrefix("ERR:") {
            // JavaScript from Apple Events is off: all that is left is the tab's title and address.
            // The browser's own error follows on the next lines; it is only there for the debug log.
            let lines = text.dropFirst(4).components(separatedBy: "\n")
            let raw = lines[0]
            let isMusic = raw.contains("YouTube Music")
            let title = raw
                .replacingOccurrences(of: " - YouTube Music", with: "")
                .replacingOccurrences(of: " - YouTube", with: "")
                // "(55) Song": YouTube puts the number of unread notifications first.
                .replacingOccurrences(of: #"^\(\d+\+?\) "#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, title != "YouTube Music", title != "YouTube" else { return (nil, false, nil) }
            if browser.usesSafariTerms {
                return readWithoutScripting(browser: browser, title: title, address: lines.count > 1 ? lines[1] : "", isMusic: isMusic, track: track)
            }
            let hint = "\(browser.scriptingHelp) for artwork and progress."
            // Without scripting there is no way to tell whether an ordinary video plays.
            guard isMusic else { return (nil, false, "\(browser.scriptingHelp) to show YouTube here.") }
            return (["paused", title, "", "", "0", "0", "YouTube Music"], false, hint)
        }

        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = object["t"] as? String, !title.isEmpty else { return (nil, false, nil) }
        let playing = (object["p"] as? Bool) ?? false
        let isMusic = (object["h"] as? String)?.hasPrefix("music.") == true
        // A paused ordinary video only stays on the card if it is the one that was just playing.
        if playing { lastYouTubeTitle = title }
        if !isMusic && !playing && title != lastYouTubeTitle { return (nil, false, nil) }
        let info = [
            playing ? "playing" : "paused",
            title,
            object["a"] as? String ?? "",
            object["i"] as? String ?? "",
            String((object["c"] as? Double) ?? 0),
            String((object["d"] as? Double) ?? 0),
            isMusic ? "YouTube Music" : "YouTube",
        ]
        return (info, false, nil)
    }

    /// Orion without page scripting: the tab gives the address for the artwork and macOS's
    /// now-playing info (`track`) the rest. If that is missing, the tab title and Core Audio
    /// still tell what plays, but not the position.
    nonisolated private static func readWithoutScripting(
        browser: Browser, title tabTitle: String, address: String, isMusic: Bool, track: NowPlaying.Track?
    ) -> (info: [String]?, denied: Bool, hint: String?) {
        let title = track?.title ?? tabTitle
        let playing = track?.playing ?? NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID)
            .contains { AudioActivity.isPlaying(pid: $0.processIdentifier) }
        if playing { lastYouTubeTitle = title }
        if !isMusic && !playing && title != lastYouTubeTitle { return (nil, false, nil) }

        let video = URLComponents(string: address)?.queryItems?.first { $0.name == "v" }?.value ?? ""
        let isPlainID = !video.isEmpty && video.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let artwork = isPlainID ? "https://i.ytimg.com/vi/\(video)/mqdefault.jpg" : ""
        DebugLog.write("youtube \(browser.name) without scripting: playing=\(playing) title=\(title) artwork=\(artwork) position=\(track?.position ?? 0)/\(track?.duration ?? 0)")
        return ([
            playing ? "playing" : "paused", title, track?.artist ?? "", artwork,
            String(track?.position ?? 0), String(track?.duration ?? 0), isMusic ? "YouTube Music" : "YouTube",
        ], false, nil)
    }

    // MARK: Artwork

    private func loadArtwork(for source: Source, url: String, key: String) {
        switch source {
        case .spotify, .youtube:
            guard let url = URL(string: url), !url.absoluteString.isEmpty else { return }
            Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = NSImage(data: data) else { return }
                await MainActor.run {
                    if self?.artworkKey == key { self?.artwork = image }
                }
            }
        case .music:
            queue.async {
                let data = Self.run("tell application \"Music\" to return data of artwork 1 of current track").descriptor?.data
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.artworkKey == key, let data, let image = NSImage(data: data) else { return }
                        self.artwork = image
                    }
                }
            }
        }
    }

    // MARK: AppleScript

    struct ScriptOutcome {
        var descriptor: NSAppleEventDescriptor?
        var denied = false
        var text: String? { descriptor?.stringValue }
    }

    /// AppleScript formats numbers with the user's decimal separator.
    nonisolated private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    @discardableResult
    nonisolated private static func run(_ source: String) -> ScriptOutcome {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            DebugLog.write("music script error: \(error[NSAppleScript.errorNumber] ?? "?") \(error[NSAppleScript.errorMessage] ?? "")")
            // -1743: the user denied (or has not yet allowed) Automation access.
            return ScriptOutcome(descriptor: nil, denied: (error[NSAppleScript.errorNumber] as? Int) == -1743)
        }
        return ScriptOutcome(descriptor: result, denied: false)
    }

    /// Picks the YouTube tab that is playing (or else the first one) and runs `javascript` in it.
    /// Returns "NOTAB" when there is none, or "ERR:<title>\n<address>\n<error>" when scripting is not allowed.
    nonisolated private static func runInYouTubeTabOutcome(browser: Browser, javascript: String, preferTitle: String = "") -> ScriptOutcome {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let playing = "(function(){var v=document.querySelector('video');return (v&&!v.paused)?'true':'false'})()"
        let script = """
        tell application "\(browser.name)"
            set firstTab to missing value
            set preferredTab to missing value
            set chosen to missing value
            repeat with w in windows
                try
                    repeat with t in tabs of w
                        try
                            set u to URL of t
                            if u contains "music.youtube.com" or u contains "youtube.com/watch" then
                                if firstTab is missing value then set firstTab to t
                                if "\(escape(preferTitle))" is not "" and (\(browser.titleProperty) of t) contains "\(escape(preferTitle))" then set preferredTab to t
                                set r to \(browser.execute(escape(playing), in: "t"))
                                if (r as string) is "true" then
                                    set chosen to t
                                    exit repeat
                                end if
                            end if
                        end try
                    end repeat
                end try
                if chosen is not missing value then exit repeat
            end repeat
            if chosen is missing value then set chosen to preferredTab
            if chosen is missing value then set chosen to firstTab
            if chosen is missing value then return "NOTAB"
            try
                return \(browser.execute(escape(javascript), in: "chosen"))
            on error message number code
                return "ERR:" & (\(browser.titleProperty) of chosen) & linefeed & (URL of chosen) & linefeed & code & " " & message
            end try
        end tell
        """
        return run(script)
    }

    nonisolated private static func runInYouTubeTab(browser: Browser, javascript: String) -> String? {
        let outcome = runInYouTubeTabOutcome(browser: browser, javascript: javascript)
        if outcome.denied { return nil }
        return outcome.text ?? ""
    }
}
