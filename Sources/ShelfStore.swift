import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// A folder on the Shelf. It only groups files; nothing moves on disk.
struct ShelfFolder: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var colorIndex: Int = 0
    var paths: [String] = []

    var urls: [URL] {
        paths.map { URL(fileURLWithPath: $0) }
    }

    static let colors: [NSColor] = [.systemBlue, .systemTeal, .systemGreen, .systemYellow,
                                    .systemOrange, .systemPink, .systemPurple, .systemGray]
}

final class ShelfStore: ObservableObject {
    @Published var items: [URL] = [] {
        didSet { save() }
    }
    @Published var folders: [ShelfFolder] = [] {
        didSet { saveFolders() }
    }
    /// The folder being viewed, nil for the top of the Shelf.
    @Published var openFolderID: UUID?
    /// Folder whose name is being edited.
    @Published var renamingID: UUID?
    @Published var renameText = ""
    /// Folder a file is being dragged over.
    @Published var dropFolderID: UUID?

    /// Files picked for a group action.
    @Published var selection: Set<URL> = []
    private var anchor: URL?

    @Published var thumbs: [URL: NSImage] = [:]
    @Published var hovered: URL?

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: "shelf") ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if let data = UserDefaults.standard.data(forKey: "shelfFolders"),
           let saved = try? JSONDecoder().decode([ShelfFolder].self, from: data) {
            folders = saved.map { f in
                var f = f
                f.paths = f.paths.filter { FileManager.default.fileExists(atPath: $0) }
                return f
            }
        }
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: "shelf")
    }

    private func saveFolders() {
        if let data = try? JSONEncoder().encode(folders) {
            UserDefaults.standard.set(data, forKey: "shelfFolders")
        }
    }

    // MARK: - What is on screen

    var openFolder: ShelfFolder? {
        guard let id = openFolderID else { return nil }
        return folders.first { $0.id == id }
    }

    /// Files shown in the current view (top of the Shelf, or the open folder).
    var visibleItems: [URL] { openFolder?.urls ?? items }

    var totalCount: Int { items.count + folders.reduce(0) { $0 + $1.paths.count } }
    var isEmpty: Bool { items.isEmpty && folders.isEmpty }

    // MARK: - Files

    /// Adds files to the top of the Shelf (used by screenshots and other features).
    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) { items.append(u) }
    }

    /// Adds dropped files to whatever the user is looking at.
    func addHere(_ urls: [URL]) {
        if let id = openFolderID { move(urls, toFolder: id) } else { add(urls) }
    }

    func remove(_ u: URL) {
        selection.remove(u)
        if let id = openFolderID, let i = folders.firstIndex(where: { $0.id == id }) {
            folders[i].paths.removeAll { $0 == u.path }
        } else {
            items.removeAll { $0 == u }
        }
    }

    /// Clears what is on screen: the open folder's files, or the whole Shelf.
    func clear() {
        clearSelection()
        if let id = openFolderID, let i = folders.firstIndex(where: { $0.id == id }) {
            folders[i].paths.removeAll()
        } else {
            items.removeAll()
            folders.removeAll()
        }
    }

    // MARK: - Folders

    @discardableResult
    func newFolder(name: String? = nil, with urls: [URL] = [], rename: Bool = true) -> UUID {
        var n = 1
        while folders.contains(where: { $0.name == "Folder \(n)" }) { n += 1 }
        let folder = ShelfFolder(name: name ?? "Folder \(n)", colorIndex: folders.count % ShelfFolder.colors.count)
        folders.insert(folder, at: 0)
        if !urls.isEmpty { move(urls, toFolder: folder.id) }
        if rename { startRename(folder.id) }
        return folder.id
    }

    /// Puts files into a folder and takes them off the top of the Shelf and other folders.
    func move(_ urls: [URL], toFolder id: UUID) {
        guard let target = folders.firstIndex(where: { $0.id == id }) else { return }
        let paths = urls.map(\.path)
        items.removeAll { paths.contains($0.path) }
        for i in folders.indices where folders[i].id != id {
            folders[i].paths.removeAll { paths.contains($0) }
        }
        for p in paths where !folders[target].paths.contains(p) { folders[target].paths.append(p) }
    }

    func moveToTop(_ urls: [URL]) {
        let paths = urls.map(\.path)
        for i in folders.indices { folders[i].paths.removeAll { paths.contains($0) } }
        add(urls)
    }

    func openFolderView(_ id: UUID?) {
        renamingID = nil
        clearSelection()
        openFolderID = id
    }

    func startRename(_ id: UUID) {
        renameText = folders.first { $0.id == id }?.name ?? ""
        renamingID = id
    }

    func commitRename() {
        guard let id = renamingID, let i = folders.firstIndex(where: { $0.id == id }) else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { folders[i].name = name }
        renamingID = nil
    }

    func setColor(_ id: UUID, _ index: Int) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].colorIndex = index
    }

    /// Removes the folder; its files go back to the top of the Shelf.
    func ungroup(_ id: UUID) {
        guard let f = folders.first(where: { $0.id == id }) else { return }
        folders.removeAll { $0.id == id }
        add(f.urls)
        if openFolderID == id { openFolderID = nil }
    }

    /// Removes the folder and its files from the Shelf (files stay on disk).
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        if openFolderID == id { openFolderID = nil }
    }

    /// Sorts loose files into Images, Videos, Audio, Documents, Archives and Other.
    func sortByType() {
        let groups: [(String, Int, (UTType) -> Bool)] = [
            ("Images", 3, { $0.conforms(to: .image) }),
            ("Videos", 5, { $0.conforms(to: .movie) || $0.conforms(to: .video) }),
            ("Audio", 6, { $0.conforms(to: .audio) }),
            ("Documents", 0, { $0.conforms(to: .pdf) || $0.conforms(to: .text) || $0.conforms(to: .presentation)
                || $0.conforms(to: .spreadsheet) || $0.conforms(to: .compositeContent) }),
            ("Archives", 4, { $0.conforms(to: .archive) || $0.conforms(to: .diskImage) }),
            ("Apps & folders", 1, { $0.conforms(to: .application) || $0.conforms(to: .folder) }),
        ]
        var buckets: [String: [URL]] = [:]
        for url in items {
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? .data
            let name = groups.first { $0.2(type) }?.0 ?? "Other"
            buckets[name, default: []].append(url)
        }
        for (name, urls) in buckets.sorted(by: { $0.key < $1.key }) {
            if let existing = folders.first(where: { $0.name == name }) {
                move(urls, toFolder: existing.id)
            } else {
                let color = groups.first { $0.0 == name }?.1 ?? 7
                let id = newFolder(name: name, rename: false)
                setColor(id, color)
                move(urls, toFolder: id)
            }
        }
    }

    // MARK: - Selection

    /// Selected files in the order they appear on screen.
    var selectedURLs: [URL] { visibleItems.filter { selection.contains($0) } }

    /// Click on a file: Shift picks a range; ⌘ or an existing selection toggles; otherwise picks just this one.
    func tap(_ url: URL) {
        let mods = NSEvent.modifierFlags
        let list = visibleItems
        if mods.contains(.shift), let a = anchor, let i = list.firstIndex(of: a), let j = list.firstIndex(of: url) {
            for u in list[min(i, j)...max(i, j)] { selection.insert(u) }
        } else if mods.contains(.command) || !selection.isEmpty {
            if selection.contains(url) { selection.remove(url) } else { selection.insert(url) }
            anchor = url
        } else {
            selection = [url]
            anchor = url
        }
    }

    func selectAll() { selection = Set(visibleItems) }
    func clearSelection() { selection.removeAll(); anchor = nil }

    /// The files an action on `url` should apply to: the whole selection if `url` is part of it.
    func targets(for url: URL) -> [URL] {
        selection.contains(url) && selection.count > 1 ? selectedURLs : [url]
    }

    func remove(_ urls: [URL]) {
        for u in urls { remove(u) }
        selection.subtract(urls)
    }

    func moveSelection(toFolder id: UUID) {
        move(selectedURLs, toFolder: id)
        clearSelection()
    }

    func copyToPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    // MARK: - Actions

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
