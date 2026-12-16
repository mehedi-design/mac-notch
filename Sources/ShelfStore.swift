import AppKit
import QuickLookThumbnailing

final class ShelfStore: ObservableObject {
    @Published var items: [URL] = [] {
        didSet { save() }
    }

    @Published var thumbs: [URL: NSImage] = [:]
    @Published var hovered: URL?

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: "shelf") ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: "shelf")
    }

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) { items.append(u) }
    }

    func remove(_ u: URL) { items.removeAll { $0 == u } }
    func clear() { items.removeAll() }

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        if service.canPerform(withItems: urls) { service.perform(withItems: urls) }
    }

    @MainActor
    func loadThumb(_ url: URL) async {
        if thumbs[url] != nil { return }
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 124, height: 124),
                                               scale: 2, representationTypes: .thumbnail)
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
            thumbs[url] = rep.nsImage
        }
    }

    func reveal(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    func open(_ u: URL) { NSWorkspace.shared.open(u) }
}
