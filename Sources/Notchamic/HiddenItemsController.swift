import AppKit

struct TrayItem: Identifiable {
    let item: MenuBarItem
    var image: NSImage?
    var appIcon: NSImage?
    var id: String { item.matchKey }
}

@MainActor
final class TrayModel: ObservableObject {
    @Published var items: [TrayItem] = []
    @Published var isLoading = false
    @Published var accessibilityGranted = Permissions.accessibilityGranted
    @Published var screenRecordingGranted = Permissions.screenRecordingGranted
}

/// Finds the hidden menu bar icons and forwards clicks to them. The notch hub shows
/// the result in its Icons tab.
@MainActor
final class HiddenItemsController {
    private unowned let manager: MenuBarManager
    let model = TrayModel()
    private var refreshTask: Task<Void, Never>?

    init(manager: MenuBarManager) {
        self.manager = manager
    }

    func refresh(on screen: NSScreen) {
        refreshTask?.cancel()
        model.accessibilityGranted = Permissions.accessibilityGranted
        model.screenRecordingGranted = Permissions.screenRecordingGranted
        guard model.accessibilityGranted else { return }
        model.isLoading = model.items.isEmpty

        let scale = screen.backingScaleFactor
        refreshTask = Task { [weak self] in
            let scanned = await Task.detached(priority: .userInitiated) { MenuBarScanner.scan() }.value
            guard let self, !Task.isCancelled else { return }

            let hidden = MenuBarScanner.hiddenItems(in: scanned, on: screen)
            let previous = Dictionary(self.model.items.map { ($0.id, $0.image) }, uniquingKeysWith: { first, _ in first })
            self.model.items = hidden.map { item in
                TrayItem(
                    item: item,
                    image: previous[item.matchKey] ?? nil,
                    appIcon: NSRunningApplication(processIdentifier: item.pid)?.icon
                )
            }
            self.model.isLoading = false

            let images = await ItemImageCapture.capture(hidden, scale: scale)
            guard !Task.isCancelled else { return }
            for index in self.model.items.indices {
                if let image = images[self.model.items[index].item.id] {
                    self.model.items[index].image = image
                }
            }
        }
    }

    func activate(_ tray: TrayItem, kind: ItemClicker.Kind) {
        let manager = self.manager
        let item = tray.item
        Task { await ItemClicker.click(item, kind: kind, manager: manager) }
    }
}
