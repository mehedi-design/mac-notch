import AppKit
import Combine
import SQLite3

/// One notification that another app showed on this Mac.
struct NotifItem: Identifiable, Equatable {
    let id: Int64
    let bundleID: String
    let appName: String
    let title: String
    let subtitle: String
    let body: String
    let date: Date

    /// Title line: the notification's title, or the app name when it has none.
    var headline: String { title.isEmpty ? appName : title }

    /// Second line: subtitle and body joined.
    var detail: String {
        [subtitle, body].filter { !$0.isEmpty }.joined(separator: " · ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

/// Reads the notifications macOS keeps in its own Notification Center list, so the
/// notch can show them. Everything is read locally; nothing leaves the Mac.
///
/// macOS 15 and later keep this list in a protected folder, so NotchAll needs
/// Full Disk Access to read it.
final class NotificationFeed: ObservableObject {
    enum Access: Equatable { case unknown, ok, needsFullDiskAccess, unavailable }

    @Published private(set) var items: [NotifItem] = []
    @Published private(set) var unread = 0
    @Published private(set) var access: Access = .unknown

    /// Called on the main thread for the newest notification that just arrived.
    var onNew: ((NotifItem) -> Void)?

    private let queue = DispatchQueue(label: "com.nirobislam.notchall.notifications", qos: .utility)
    private var timer: Timer?
    private var lastID: Int64 = -1
    private var lastStamp: String = ""
    private var nameCache: [String: String] = [:]
    private static var iconCache: [String: NSImage] = [:]
    private let maxItems = 60
    private let ownBundle = Bundle.main.bundleIdentifier ?? "com.nirobislam.notchall"

    var enabled: Bool { UserDefaults.standard.object(forKey: "notchNotifications") as? Bool ?? true }

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    func markRead() { unread = 0 }

    func clear() {
        items.removeAll()
        unread = 0
    }

    func remove(_ item: NotifItem) {
        items.removeAll { $0.id == item.id }
    }

    func open(_ item: NotifItem) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Check again right away, for example after the user granted access.
    func refresh() {
        lastStamp = ""
        poll()
    }

    static func icon(for bundleID: String) -> NSImage {
        if let cached = iconCache[bundleID] { return cached }
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSImage(systemSymbolName: "app.badge.fill", accessibilityDescription: nil) ?? NSImage()
        }
        iconCache[bundleID] = image
        return image
    }

    // MARK: - Reading the database

    private static var candidatePaths: [String] {
        var out: [String] = []
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        out.append(home + "/Library/Group Containers/group.com.apple.usernoted/db2/db") // macOS 15+
        var buf = [CChar](repeating: 0, count: 1024)
        if confstr(_CS_DARWIN_USER_DIR, &buf, buf.count) > 0 {
            out.append(String(cString: buf) + "com.apple.notificationcenter/db2/db") // macOS 14
        }
        return out
    }

    private func poll() {
        guard enabled else { return }
        queue.async { [weak self] in self?.readChanges() }
    }

    private func setAccess(_ a: Access) {
        DispatchQueue.main.async { if self.access != a { self.access = a } }
    }

    private func readChanges() {
        let fm = FileManager.default
        guard let path = Self.candidatePaths.first(where: { fm.fileExists(atPath: $0) }) else {
            setAccess(.unavailable)
            return
        }
        // A protected file "exists" but can't be opened without Full Disk Access.
        guard let handle = FileHandle(forReadingAtPath: path) else {
            setAccess(.needsFullDiskAccess)
            return
        }
        try? handle.close()

        // Skip work when nothing changed since the last look.
        let stamp = ["", "-wal"].map { suffix -> String in
            let a = try? fm.attributesOfItem(atPath: path + suffix)
            let d = (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let s = (a?[.size] as? NSNumber)?.int64Value ?? 0
            return "\(d)/\(s)"
        }.joined(separator: "|")
        if stamp == lastStamp { return }

        // Work on a private copy so the live database is never locked or changed.
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("NotchAllNotifications", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let copy = dir.appendingPathComponent("db")
        for suffix in ["", "-wal", "-shm"] {
            let dst = URL(fileURLWithPath: copy.path + suffix)
            try? fm.removeItem(at: dst)
            if let data = fm.contents(atPath: path + suffix) {
                try? data.write(to: dst)
            }
        }
        guard fm.fileExists(atPath: copy.path) else {
            setAccess(.needsFullDiskAccess)
            return
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return
        }
        defer { sqlite3_close(db) }

        let first = lastID < 0
        let sql = """
        SELECT r.rec_id, a.identifier, r.data, r.delivered_date
        FROM record r LEFT JOIN app a ON a.app_id = r.app_id
        WHERE r.rec_id > ? ORDER BY r.rec_id DESC LIMIT ?
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            setAccess(.unavailable)
            return
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, max(lastID, 0))
        sqlite3_bind_int(stmt, 2, first ? 30 : 20)

        var found: [NotifItem] = []
        var newest = lastID
        while sqlite3_step(stmt) == SQLITE_ROW {
            let recID = sqlite3_column_int64(stmt, 0)
            newest = max(newest, recID)
            var bundle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            guard let blob = sqlite3_column_blob(stmt, 2) else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 2)))
            guard let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
            else { continue }
            let req = plist["req"] as? [String: Any] ?? [:]
            if bundle.isEmpty { bundle = plist["app"] as? String ?? "" }
            if bundle.isEmpty || bundle.caseInsensitiveCompare(ownBundle) == .orderedSame { continue }

            let title = (req["titl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = (req["subt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = (req["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty && body.isEmpty { continue }

            var date = Date()
            if sqlite3_column_type(stmt, 3) != SQLITE_NULL {
                date = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 3))
            } else if let d = plist["date"] as? Double {
                date = Date(timeIntervalSinceReferenceDate: d)
            }
            found.append(NotifItem(id: recID, bundleID: bundle, appName: appName(for: bundle),
                                   title: title, subtitle: subtitle, body: body, date: date))
        }
        lastStamp = stamp
        let isFirst = first
        lastID = max(newest, 0)
        setAccess(.ok)
        guard !found.isEmpty else { return }

        DispatchQueue.main.async {
            let known = Set(self.items.map(\.id))
            let fresh = found.filter { !known.contains($0.id) }
            guard !fresh.isEmpty else { return }
            self.items = Array((fresh + self.items).prefix(self.maxItems))
            if isFirst { return } // history from before NotchAll started: no banner
            // Only alert for notifications that just arrived, not old ones that moved.
            let recent = fresh.filter { Date().timeIntervalSince($0.date) < 120 }
            self.unread += recent.count
            if let newest = recent.first { self.onNew?(newest) }
        }
    }

    private func appName(for bundleID: String) -> String {
        if let n = nameCache[bundleID] { return n }
        var name = bundleID.split(separator: ".").last.map(String.init)?.capitalized ?? bundleID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        }
        nameCache[bundleID] = name
        return name
    }
}
