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
    private var watcher: DispatchSourceFileSystemObject?
    private var watchedInode: UInt64 = 0
    private var reading = false
    private let ownBundle = Bundle.main.bundleIdentifier ?? "com.nirobislam.notchall"

    var enabled: Bool { UserDefaults.standard.object(forKey: "notchNotifications") as? Bool ?? true }

    func start() {
        poll()
        // A cheap check (file size and time only) several times a second, plus a
        // file watcher that reacts the moment macOS writes a new notification.
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.poll() }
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
        queue.async { [weak self] in
            guard let self, !self.reading else { return }
            self.reading = true
            self.readChanges()
            self.reading = false
        }
    }

    /// Watch the write-ahead log, where macOS writes new notifications first.
    /// Runs on `queue`. Re-arms itself when macOS replaces the file.
    private func watch(_ path: String) {
        let wal = path + "-wal"
        let inode = ((try? FileManager.default.attributesOfItem(atPath: wal))?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        if inode == 0 || (inode == watchedInode && watcher != nil) { return }
        watcher?.cancel()
        watcher = nil
        let fd = Darwin.open(wal, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: queue)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            if !src.data.intersection([.delete, .rename]).isEmpty {
                src.cancel()
                self.watcher = nil
                self.watchedInode = 0
            }
            // Give SQLite a moment to finish the write, then read.
            self.queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, !self.reading else { return }
                self.reading = true
                self.readChanges()
                self.reading = false
            }
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        watcher = src
        watchedInode = inode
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
        watch(path)
        if stamp == lastStamp { return }

        // Fast path: read the live list directly, read-only.
        let uriPath = path.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "?", with: "%3f").replacingOccurrences(of: "#", with: "%23")
        if let found = query(dbPath: "file:" + uriPath + "?mode=ro", uri: true) {
            finish(found, stamp: stamp)
            return
        }

        // Fallback: work on a private copy so the live list is never locked.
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
        guard let found = query(dbPath: copy.path, uri: false) else { return } // try again on the next look
        finish(found, stamp: stamp)
    }

    /// Reads notifications newer than the last one seen. nil when the list can't be read.
    private func query(dbPath: String, uri: Bool) -> [NotifItem]? {
        var db: OpaquePointer?
        let flags = uri ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_URI) : SQLITE_OPEN_READWRITE
        guard sqlite3_open_v2(dbPath, &db, flags, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 150)

        let first = lastID < 0
        let sql = """
        SELECT r.rec_id, a.identifier, r.data, r.delivered_date
        FROM record r LEFT JOIN app a ON a.app_id = r.app_id
        WHERE r.rec_id > ? ORDER BY r.rec_id DESC LIMIT ?
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, max(lastID, 0))
        sqlite3_bind_int(stmt, 2, first ? 30 : 20)

        var found: [NotifItem] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            defer { rc = sqlite3_step(stmt) }
            let recID = sqlite3_column_int64(stmt, 0)
            var bundle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            guard let blob = sqlite3_column_blob(stmt, 2) else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 2)))
            guard let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
            else { continue }
            let req = plist["req"] as? [String: Any] ?? [:]
            if bundle.isEmpty { bundle = plist["app"] as? String ?? "" }
            if bundle.isEmpty || bundle.caseInsensitiveCompare(ownBundle) == .orderedSame {
                found.append(NotifItem(id: recID, bundleID: "", appName: "", title: "", subtitle: "", body: "", date: Date()))
                continue
            }
            let title = (req["titl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = (req["subt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = (req["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            var date = Date()
            if sqlite3_column_type(stmt, 3) != SQLITE_NULL {
                date = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 3))
            } else if let d = plist["date"] as? Double {
                date = Date(timeIntervalSinceReferenceDate: d)
            }
            found.append(NotifItem(id: recID, bundleID: bundle, appName: appName(for: bundle),
                                   title: title, subtitle: subtitle, body: body, date: date))
        }
        if rc != SQLITE_DONE { return nil } // busy or locked: try again on the next look
        return found
    }

    /// Records what was read and tells the UI about new notifications.
    private func finish(_ rows: [NotifItem], stamp: String) {
        let isFirst = lastID < 0
        lastID = max(lastID, rows.map(\.id).max() ?? 0, 0)
        lastStamp = stamp
        setAccess(.ok)
        let found = rows.filter { !$0.bundleID.isEmpty && !($0.title.isEmpty && $0.body.isEmpty) }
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
