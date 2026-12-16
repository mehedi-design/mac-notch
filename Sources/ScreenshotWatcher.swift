import Foundation
import Darwin

/// Puts every new screenshot on the Shelf, ready to drag anywhere.
final class ScreenshotWatcher {
    var onNew: ((URL) -> Void)?

    private var known = Set<String>()
    private var timer: Timer?
    private var lastFolder = ""

    var enabled: Bool { UserDefaults.standard.object(forKey: "screenshotShelf") as? Bool ?? true }

    /// The folder macOS saves screenshots to (Screenshot app › Options › Save to).
    var folder: URL {
        if let loc = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !loc.isEmpty {
            return URL(fileURLWithPath: (loc as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
    }

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.scan()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.scan() }
    }

    private func scan() {
        guard enabled else { return }
        let dir = folder
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        let visible = Set(names.filter { !$0.hasPrefix(".") })

        // First look at a folder: remember what's already there.
        if dir.path != lastFolder {
            lastFolder = dir.path
            known = visible
            return
        }

        let fresh = visible.subtracting(known)
        known = visible
        for name in fresh.sorted() {
            let url = dir.appendingPathComponent(name)
            guard isScreenshot(url) else { continue }
            let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            guard Date().timeIntervalSince(mod) < 120 else { continue }
            onNew?(url)
        }
    }

    private func isScreenshot(_ url: URL) -> Bool {
        // macOS tags screenshots and screen recordings with this attribute (any language).
        if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) >= 0 { return true }
        let n = url.lastPathComponent
        return n.hasPrefix("Screenshot") || n.hasPrefix("Screen Shot") || n.hasPrefix("Screen Recording")
    }
}
