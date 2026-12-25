import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The notch's home page: music, next meeting, AI usage, a note and the focus timer,
/// side by side.
struct DashboardView: View {
    @ObservedObject var music: MusicController
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var notes: NotesStore
    @ObservedObject var pomodoro: PomodoroModel
    @ObservedObject var ai: AIUsageStore
    @ObservedObject var layout: HubLayout
    let onOpenAI: () -> Void

    var body: some View {
        // Only the cards that have something to show.
        CardRow {
            ForEach(layout.cards[.home] ?? [], id: \.self) { card in
                switch card {
                case .music: MusicCard(music: music).card(card)
                case .agenda: AgendaCard(store: calendar).card(card)
                case .ai: AISummaryCard(store: ai, onOpen: onOpenAI).card(card)
                case .note: NotesCard(store: notes).card(card)
                case .timer: TimerCard(model: pomodoro).card(card)
                case .start: StartCard(layout: layout, pomodoro: pomodoro, isAlone: layout.cards[.home]?.count == 1).card(card)
                default: EmptyView()
                }
            }
        }
        .overlay {
            if layout.cards[.home]?.isEmpty == true {
                Text("Nothing to show right now.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func card() -> some View {
        self
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

func caption(_ text: String) -> some View {
    Text(text.uppercased())
        .font(.system(size: 9, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(Color.white.opacity(0.55))
}

// MARK: Music

private struct MusicCard: View {
    @ObservedObject var music: MusicController

    var body: some View {
        Group {
            if music.automationDenied {
                placeholder(
                    "Allow control of your music app",
                    detail: "System Settings → Privacy & Security → Automation\nTurn on Notchamic for Spotify, Music and your browser.",
                    button: "Open Settings"
                ) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else if music.title.isEmpty {
                placeholder("Nothing playing", detail: music.hint ?? "Play something in Spotify, Apple Music or YouTube.", button: nil) {}
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        artwork
                        VStack(alignment: .leading, spacing: 2) {
                            if !music.sourceLabel.isEmpty {
                                Text(music.sourceLabel.uppercased())
                                    .font(.system(size: 8, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(Color.white.opacity(0.55))
                            }
                            Text(music.title).font(.system(size: 13, weight: .bold)).lineLimit(2)
                            Text(music.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    // Right under the artwork and title.
                    // Hidden when the source does not tell how long the track is.
                    if music.duration > 0 { progress }
                    controls
                    if let hint = music.hint {
                        Text(hint)
                            .font(.system(size: 8))
                            .foregroundStyle(Color.orange.opacity(0.9))
                            .lineLimit(2)
                            .help(hint)
                    }
                }
            }
        }
        .card()
    }

    private var artwork: some View {
        Group {
            if let image = music.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: 24)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var progress: some View {
        VStack(spacing: 0) {
            // Tall invisible hit area so the thin bar is easy to click and drag.
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                    Capsule().fill(Color.white.opacity(0.9))
                        .frame(width: max(4, proxy.size.width * fraction), height: 4)
                    Circle().fill(Color.white)
                        .frame(width: 9, height: 9)
                        .offset(x: max(0, proxy.size.width * fraction - 4.5))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in music.scrub(to: value.location.x / max(proxy.size.width, 1), commit: false) }
                        .onEnded { value in music.scrub(to: value.location.x / max(proxy.size.width, 1), commit: true) }
                )
            }
            .frame(height: 16)
            .help("Click or drag to jump to a position")
            HStack {
                Text(Self.time(music.position))
                Spacer()
                Text(Self.time(music.duration))
            }
            .font(.system(size: 8, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private var fraction: CGFloat {
        guard music.duration > 0 else { return 0 }
        return CGFloat(min(max(music.position / music.duration, 0), 1))
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            button("backward.fill", 12, music.previous)
            if music.duration > 0 { button("gobackward.10", 13) { music.skip(by: -10) } }
            button(music.isPlaying ? "pause.fill" : "play.fill", 20, music.playPause)
            if music.duration > 0 { button("goforward.10", 13) { music.skip(by: 10) } }
            button("forward.fill", 12, music.next)
            Spacer(minLength: 0)
        }
    }

    private func button(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size)) }
            .buttonStyle(.plain)
    }

    private func placeholder(_ title: String, detail: String, button: String?, action: @escaping () -> Void) -> some View {
        VStack(spacing: 5) {
            Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let button { Button(button, action: action).controlSize(.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static func time(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: Agenda

private struct AgendaCard: View {
    @ObservedObject var store: CalendarStore

    var body: some View {
        Group {
            switch store.status {
            case .unknown:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .denied:
                VStack(spacing: 5) {
                    Image(systemName: "calendar").font(.system(size: 22)).foregroundStyle(.secondary)
                    Text("Calendar access is off").font(.system(size: 12, weight: .semibold))
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                content
            }
        }
        .card()
    }

    @ViewBuilder
    private var content: some View {
        if let next = store.nextEvent {
            VStack(alignment: .leading, spacing: 5) {
                caption("Next up")
                HStack(alignment: .top, spacing: 7) {
                    Capsule().fill(Color(nsColor: next.color)).frame(width: 3, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.title).font(.system(size: 13, weight: .bold)).lineLimit(2)
                        countdown(next)
                    }
                }
                if let join = next.joinURL {
                    Button {
                        NSWorkspace.shared.open(join)
                    } label: {
                        Label("Join", systemImage: "video.fill").font(.system(size: 11, weight: .semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                Spacer(minLength: 0)
                ForEach(Array(store.following.prefix(2))) { event in
                    HStack(spacing: 6) {
                        Circle().fill(Color(nsColor: event.color)).frame(width: 5, height: 5)
                        Text(event.title).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 10))
                }
            }
        } else {
            VStack(spacing: 4) {
                Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundStyle(.secondary)
                Text("No more meetings").font(.system(size: 12, weight: .semibold))
                Text("Nothing on your calendar for now.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func countdown(_ event: CalendarStore.Event) -> some View {
        let range = "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        VStack(alignment: .leading, spacing: 1) {
            if event.start <= Date() {
                Text("Happening now").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.green)
            } else {
                HStack(spacing: 3) {
                    Text("in")
                    Text(event.start, style: .relative)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.brand)
            }
            Text(range).font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

// MARK: Start

/// Small buttons for the note and the timer while neither is in use.
private struct StartCard: View {
    @ObservedObject var layout: HubLayout
    @ObservedObject var pomodoro: PomodoroModel
    let isAlone: Bool

    var body: some View {
        let row = isAlone ? AnyLayout(HStackLayout(spacing: HubLayout.spacing)) : AnyLayout(VStackLayout(spacing: HubLayout.spacing))
        row {
            if layout.offersNote {
                tile("square.and.pencil", "New note", nil) { layout.openNote() }
            }
            if layout.offersTimer {
                tile("timer", "Start focus", pomodoro.completedToday > 0 ? "\(pomodoro.completedToday) done today" : "25 minutes") { pomodoro.start() }
            }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color.brand)
                Text(title).font(.system(size: 11, weight: .semibold))
                if let detail { Text(detail).font(.system(size: 9)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Notes

private struct NotesCard: View {
    @ObservedObject var store: NotesStore
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("Quick note")
            ZStack(alignment: .topLeading) {
                if store.text.isEmpty {
                    Text("What's on your mind?")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $store.text)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
            }
        }
        .card()
        // An empty note is only here because it was just opened to write.
        .onAppear { if store.text.isEmpty { DispatchQueue.main.async { isFocused = true } } }
    }
}

// MARK: Timer

private struct TimerCard: View {
    @ObservedObject var model: PomodoroModel

    var body: some View {
        VStack(spacing: 6) {
            caption(model.phase.rawValue)
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: model.progress)
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(timeString)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 80, height: 80)

            HStack(spacing: 14) {
                Button { model.reset() } label: { Image(systemName: "arrow.counterclockwise").font(.system(size: 11)) }
                Button { model.toggle() } label: { Image(systemName: model.isRunning ? "pause.fill" : "play.fill").font(.system(size: 15)) }
                Button { model.skip() } label: { Image(systemName: "forward.end.fill").font(.system(size: 11)) }
            }
            .buttonStyle(.plain)

            Text("\(model.completedToday) done today")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private var timeString: String {
        let total = Int(model.remaining.rounded(.up))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: Mirror

struct MirrorPage: View {
    @ObservedObject var model: MirrorModel

    var body: some View {
        Group {
            switch model.authorization {
            case .denied, .restricted:
                VStack(spacing: 6) {
                    Text("Camera access is off").font(.system(size: 13, weight: .semibold))
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            default:
                if model.hasCamera {
                    CameraPreview(session: model.session)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    Text("No camera found").font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ view: PreviewView, context: Context) {}

    final class PreviewView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = previewLayer
            // Mirror horizontally, like a real mirror.
            previewLayer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        }

        required init?(coder: NSCoder) { fatalError() }
    }
}
