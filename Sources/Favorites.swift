import AppKit

/// Favorite apps, folders and files, opened with one click from the notch.
final class FavoritesStore: ObservableObject {
    @Published var items: [URL] = [] {
        didSet { save() }
    }

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: "favorites")
    }

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) && items.count < 24 { items.append(u) }
    }

    func remove(_ u: URL) { items.removeAll { $0 == u } }

    func move(_ u: URL, by offset: Int) {
        guard let i = items.firstIndex(of: u) else { return }
        let j = max(0, min(items.count - 1, i + offset))
        guard i != j else { return }
        items.swapAt(i, j)
    }

    func open(_ u: URL) { NSWorkspace.shared.open(u) }

    func name(_ u: URL) -> String {
        FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Opens a picker for apps, folders or files.
    func pick() {
        let panel = NSOpenPanel()
        panel.title = "Add to Favorites"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK { add(panel.urls) }
    }
}
