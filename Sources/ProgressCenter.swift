import Foundation

struct ProgressItem: Identifiable, Equatable {
    let id: String
    var title: String
    var value: Double?        // nil = unknown total
    var detail: String = ""
    var updated = Date()
}

/// Progress bars come from two places:
/// 1. Any script:  open -g "notchall://progress?id=export&title=Export&value=42"
///                 open -g "notchall://progress?id=export&done=1"
/// 2. Browser downloads in ~/Downloads (.crdownload / .download / .part)
final class ProgressCenter: ObservableObject {
    @Published var items: [ProgressItem] = []
    var onFinish: ((String) -> Void)?

    private var timer: Timer?
    private var downloadSizes: [String: Int64] = [:]

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.scanDownloads()
            self?.dropStale()
        }
    }

    func handle(url: URL) {
        guard url.scheme == "notchall" else { return }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // Anything (even a web page) can open this URL: keep text short and single-line.
        func v(_ k: String) -> String? {
            q.first { $0.name == k }?.value.map {
                String($0.components(separatedBy: .controlCharacters).joined(separator: " ").prefix(60))
            }
        }

        let id = v("id") ?? v("title") ?? "default"
        if v("done") != nil { finish(id); return }

        var value = v("value").flatMap { Double($0) }
        if let x = value, x > 1 { value = min(1, x / 100) }   // 42 => 42%
        let title = v("title") ?? existing(id)?.title ?? "Working"
        if existing(id) == nil, items.filter({ !$0.id.hasPrefix("dl:") }).count >= 5 { return }
        upsert(ProgressItem(id: id, title: title, value: value, detail: v("detail") ?? ""))
        if let x = value, x >= 1 { finish(id) }
    }

    private func existing(_ id: String) -> ProgressItem? { items.first { $0.id == id } }

    private func upsert(_ item: ProgressItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.append(item)
        }
    }

    func finish(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let title = items[i].title
        items.remove(at: i)
        onFinish?(title)
    }

    private func dropStale() {
        let now = Date()
        items.removeAll { !$0.id.hasPrefix("dl:") && now.timeIntervalSince($0.updated) > 600 }
    }

    // MARK: downloads

    private func scanDownloads() {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }

        let partialExt = [".crdownload", ".download", ".part"]
        var seen = Set<String>()
        for name in names {
            guard let ext = partialExt.first(where: { name.hasSuffix($0) }) else { continue }
            let id = "dl:" + name
            seen.insert(id)
            var shown = String(name.dropLast(ext.count))
            if shown.hasPrefix("Unconfirmed") { shown = "New file" }
            let size = sizeOf(dir.appendingPathComponent(name))
            let last = downloadSizes[id] ?? size
            downloadSizes[id] = size
            let speed = max(0, Double(size - last) / 2)
            let detail = Fmt.size(size) + (speed > 0 ? " · " + Fmt.size(Int64(speed)) + "/s" : "")
            upsert(ProgressItem(id: id, title: "Downloading " + shown, value: nil, detail: detail))
        }
        for item in items where item.id.hasPrefix("dl:") && !seen.contains(item.id) {
            downloadSizes[item.id] = nil
            finish(item.id)
        }
    }

    private func sizeOf(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in e {
                total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }
}
