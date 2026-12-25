import Foundation

/// One scratchpad note, saved as you type.
@MainActor
final class NotesStore: ObservableObject {
    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: "quickNote") }
    }

    init() {
        text = UserDefaults.standard.string(forKey: "quickNote") ?? ""
    }
}
