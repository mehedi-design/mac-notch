import AppKit
import Security

/// Auto-update from GitHub Releases: checks the latest release, downloads
/// NotchAll.zip, swaps the app in place and relaunches.
final class Updater: ObservableObject {
    static let repo = "mehedi-design/mac-notch"

    @Published var latestVersion: String?
    @Published var updateAvailable = false
    @Published var working = false
    @Published var status = ""
    @Published var autoInstall: Bool = (UserDefaults.standard.object(forKey: "autoInstallUpdates") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoInstall, forKey: "autoInstallUpdates") }
    }

    /// Called when an update is found but auto-install is off.
    var onAvailable: ((String) -> Void)?
    private var downloadURL: URL?

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check(manual: false) }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check(manual: false) }
        RunLoop.main.add(t, forMode: .common)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func check(manual: Bool) {
        if working { return }
        if manual { status = "Checking for updates…" }
        guard let api = URL(string: "https://api.github.com/repos/\(Updater.repo)/releases/latest") else { return }
        var req = URLRequest(url: api)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self else { return }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                DispatchQueue.main.async { if manual { self.status = "Couldn't check for updates" } }
                return
            }
            let v = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let assets = (json["assets"] as? [[String: Any]]) ?? []
            let zip = assets.first { (($0["name"] as? String) ?? "").hasSuffix(".zip") }
            let url = (zip?["browser_download_url"] as? String).flatMap { URL(string: $0) }
            DispatchQueue.main.async {
                self.latestVersion = v
                self.downloadURL = url
                self.updateAvailable = url != nil && Updater.isNewer(v, than: self.currentVersion)
                if self.updateAvailable {
                    self.status = "Version \(v) is available"
                    if manual || self.autoInstall {
                        // A manual "Check now" always installs right away.
                        self.install()
                    } else {
                        self.onAvailable?(v)
                    }
                } else if manual {
                    self.status = "You're up to date (v\(self.currentVersion))"
                }
            }
        }.resume()
    }

    func install() {
        guard let url = downloadURL, !working else { return }
        working = true
        status = "Downloading update…"
        URLSession.shared.downloadTask(with: url) { [weak self] tmp, _, err in
            guard let self else { return }
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("NotchAllUpdate-\(UUID().uuidString)")
            guard let tmp, err == nil,
                  (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil else {
                DispatchQueue.main.async { self.working = false; self.status = "Update download failed" }
                return
            }
            let zipURL = work.appendingPathComponent("update.zip")
            try? fm.moveItem(at: tmp, to: zipURL)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, work.path]
            try? unzip.run()
            unzip.waitUntilExit()

            let items = (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)) ?? []
            guard unzip.terminationStatus == 0,
                  let newApp = items.first(where: { $0.pathExtension == "app" }) else {
                try? fm.removeItem(at: work)
                DispatchQueue.main.async { self.working = false; self.status = "Update package is invalid" }
                return
            }
            // Only install code signed by the same certificate as this copy.
            guard Updater.signedLikeSelf(newApp) else {
                try? fm.removeItem(at: work)
                DispatchQueue.main.async { self.working = false; self.status = "Update rejected: signature doesn't match" }
                return
            }

            // Paths go in as arguments, never pasted into the script text.
            let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.3; done
            rm -rf "$2"
            /usr/bin/ditto "$3" "$2"
            /usr/bin/xattr -dr com.apple.quarantine "$2" 2>/dev/null
            /usr/bin/open "$2"
            rm -rf "$4"
            """
            let sh = Process()
            sh.executableURL = URL(fileURLWithPath: "/bin/bash")
            sh.arguments = ["-c", script, "notchall-update",
                            String(ProcessInfo.processInfo.processIdentifier),
                            Bundle.main.bundleURL.path, newApp.path, work.path]
            do {
                try sh.run()
                DispatchQueue.main.async {
                    self.status = "Installing update…"
                    UserDefaults.standard.set(true, forKey: "justUpdated")
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async { self.working = false; self.status = "Update failed" }
            }
        }.resume()
    }

    /// True when `app` has a valid, strict signature that meets this running app's
    /// designated requirement (same bundle id + same signing certificate).
    /// Ad-hoc builds have a cdhash-only requirement, so they never accept updates.
    static func signedLikeSelf(_ app: URL) -> Bool {
        var me: SecCode?, meStatic: SecStaticCode?, req: SecRequirement?, new: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &req) == errSecSuccess, let req,
              SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess, let new
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(new, flags, req) == errSecSuccess
    }
}
