import AppKit
import SwiftUI

struct TrayFile: Identifiable, Codable, Equatable {
    var id = UUID()
    var url: URL

    var isFile: Bool { url.isFileURL }
    var name: String { isFile ? url.lastPathComponent : (url.host ?? url.absoluteString) }
}

/// A shelf for files and links: drop them on the notch now, drag them out later.
/// Files are kept as references, nothing is copied.
@MainActor
final class FileTrayStore: ObservableObject {
    @Published private(set) var files: [TrayFile] = []

    private let key = "fileTray"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([TrayFile].self, from: data) {
            files = saved.filter { !$0.isFile || FileManager.default.fileExists(atPath: $0.url.path) }
        }
    }

    func add(providers: [NSItemProvider]) {
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async { self?.add(url) }
            }
        }
    }

    func add(_ url: URL) {
        // Links are opened with a click, so nothing that starts other apps.
        guard url.isFileURL || ["http", "https"].contains(url.scheme?.lowercased()),
              !files.contains(where: { $0.url == url }) else { return }
        files.insert(TrayFile(url: url), at: 0)
        save()
    }

    func remove(_ file: TrayFile) {
        files.removeAll { $0.id == file.id }
        save()
    }

    func clear() {
        files.removeAll()
        save()
    }

    func open(_ file: TrayFile) {
        NSWorkspace.shared.open(file.url)
    }

    func reveal(_ file: TrayFile) {
        if file.isFile {
            NSWorkspace.shared.activateFileViewerSelecting([file.url])
        } else {
            NSWorkspace.shared.open(file.url)
        }
    }

    func airDrop(_ items: [TrayFile]) {
        let urls = items.map(\.url)
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        if service.canPerform(withItems: urls) {
            service.perform(withItems: urls)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(files) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct FilesTab: View {
    @ObservedObject var store: FileTrayStore

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 10)]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(store.files.isEmpty ? "File tray" : "\(store.files.count) item\(store.files.count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !store.files.isEmpty {
                    Button { store.airDrop(store.files) } label: {
                        Label("AirDrop all", systemImage: "airplayaudio")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    Button("Clear") { store.clear() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            if store.files.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text("Drop files or links on the notch").font(.system(size: 13, weight: .semibold))
                    Text("They wait here until you drag them out or AirDrop them.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                )
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(store.files) { file in
                            FileTile(file: file, store: store)
                        }
                    }
                }
            }
        }
    }
}

private struct FileTile: View {
    let file: TrayFile
    let store: FileTrayStore

    var body: some View {
        VStack(spacing: 4) {
            icon
                .frame(width: 44, height: 44)
            Text(file.name)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: 84, height: 76)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
        .contentShape(Rectangle())
        .onTapGesture { store.open(file) }
        .onDrag {
            file.isFile
                ? (NSItemProvider(contentsOf: file.url) ?? NSItemProvider())
                : NSItemProvider(object: file.url as NSURL)
        }
        .contextMenu {
            Button(file.isFile ? "Reveal in Finder" : "Open Link") { store.reveal(file) }
            Button("AirDrop") { store.airDrop([file]) }
            Button("Remove") { store.remove(file) }
        }
        .help(file.isFile ? file.url.path : file.url.absoluteString)
    }

    @ViewBuilder
    private var icon: some View {
        if file.isFile {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "link.circle.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Color.brand)
        }
    }
}
