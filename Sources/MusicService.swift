import AppKit

struct TrackInfo: Equatable, Identifiable {
    var id: String { appBundleID + "|" + title }
    var title = ""
    var artist = ""
    var playing = false
    var position: Double = 0
    var duration: Double = 0
    var source = ""          // "system", "spotify" or "music"
    var artworkURL = ""
    var appBundleID = ""     // app that is playing (Chrome, Safari, Spotify…)
}

/// Now playing from any app (Chrome, Safari, YouTube, Spotify, Music, VLC…).
///
/// macOS 15.4+ only lets Apple-signed binaries read the system's now-playing
/// info, so NotchAll uses the open-source MediaRemote Adapter
/// (github.com/ungive/mediaremote-adapter): /usr/bin/perl loads a small
/// bundled framework and streams JSON updates. If the adapter is missing or
/// stops working, NotchAll falls back to AppleScript for Spotify and Music.
final class MusicService: NSObject, ObservableObject {
    @Published var track: TrackInfo?
    @Published var artwork: NSImage?
    @Published var appIcon: NSImage?

    /// Everything that is playing (or paused) right now, one per app: the slides.
    @Published var sessions: [TrackInfo] = []
    @Published var artworks: [String: NSImage] = [:]     // by session id
    @Published var pageID: String?
    /// Set by the app: poll more often while the panel is open.
    var panelOpen = false

    static let mediaApps = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.apple.Safari", "company.thebrowser.Browser",
        "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.spotify.client", "com.apple.Music",
        "com.apple.podcasts", "com.apple.TV", "org.videolan.vlc", "com.colliderli.iina",
        "com.tidal.desktop", "com.amazon.music", "com.apple.QuickTimePlayerX", "com.deezer.deezer-desktop"
    ]
    private var sessionTimer: Timer?
    private var sessionTicks = 0
    private var sessionBusy = false
    private var otherSessions: [TrackInfo] = []

    // Adapter mode
    private var adapter: Process?
    private var buffer = Data()
    private var state: [String: Any] = [:]
    private var useAdapter = false
    private var restarts = 0
    private var elapsedBase: Double = 0
    private var timestampBase: Date?
    private var rateBase: Double = 0
    private var artworkKey = ""
    private var iconBundle = ""
    private var positionTimer: Timer?

    // AppleScript fallback mode
    private var pollTimer: Timer?
    private let queue = DispatchQueue(label: "notchall.music")
    private var busy = false
    private let spotifyID = "com.spotify.client"
    private let musicID = "com.apple.Music"

    override init() {
        super.init()
        if adapterPaths() != nil {
            useAdapter = true
            startAdapter()
        } else {
            startAppleScript()
        }
        positionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tickPosition()
        }
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.sessionTicks += 1
            if self.sessionTicks >= (self.panelOpen ? 3 : 12) {
                self.sessionTicks = 0
                self.refreshSessions()
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: nil) { [weak self] _ in
            self?.adapter?.terminate()
        }
    }

    // MARK: - Adapter

    private func adapterPaths() -> (script: String, framework: String)? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let script = res.appendingPathComponent("mediaremote-adapter.pl").path
        let framework = res.appendingPathComponent("MediaRemoteAdapter.framework").path
        let fm = FileManager.default
        guard fm.fileExists(atPath: script), fm.fileExists(atPath: framework) else { return nil }
        return (script, framework)
    }

    private func startAdapter() {
        guard let paths = adapterPaths() else { fallBack(); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [paths.script, paths.framework, "stream", "--micros", "--debounce=80"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] _ in
            out.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async { self?.adapterExited() }
        }
        do {
            try p.run()
            adapter = p
            buffer = Data()
            state = [:]
        } catch {
            fallBack()
        }
    }

    private func adapterExited() {
        adapter = nil
        guard useAdapter else { return }
        restarts += 1
        if restarts > 5 {
            fallBack()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(restarts) * 2) { [weak self] in
            if self?.useAdapter == true { self?.startAdapter() }
        }
    }

    private func fallBack() {
        useAdapter = false
        adapter?.terminate()
        adapter = nil
        startAppleScript()
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            handleLine(line)
        }
    }

    private func handleLine(_ line: Data) {
        guard !line.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = obj["payload"] as? [String: Any] else { return }
        restarts = 0
        if (obj["diff"] as? Bool) == true {
            for (k, v) in payload {
                if v is NSNull { state.removeValue(forKey: k) } else { state[k] = v }
            }
        } else {
            state = payload
        }
        applyState()
    }

    private func applyState() {
        guard let title = state["title"] as? String, !title.isEmpty else {
            track = nil
            artwork = nil
            appIcon = nil
            artworkKey = ""
            rebuildSessions()
            return
        }
        let playing = state["playing"] as? Bool ?? false
        let duration = (state["durationMicros"] as? Double ?? 0) / 1_000_000
        elapsedBase = (state["elapsedTimeMicros"] as? Double ?? 0) / 1_000_000
        timestampBase = (state["timestampEpochMicros"] as? Double).map { Date(timeIntervalSince1970: $0 / 1_000_000) }
        rateBase = state["playbackRate"] as? Double ?? (playing ? 1 : 0)

        let bundle = (state["parentApplicationBundleIdentifier"] as? String)
            ?? (state["bundleIdentifier"] as? String) ?? ""
        let artist = (state["artist"] as? String) ?? (state["album"] as? String) ?? appName(bundle)

        var t = TrackInfo(title: title, artist: artist, playing: playing, position: 0,
                          duration: duration, source: "system", appBundleID: bundle)
        t.position = currentPosition(playing: playing, duration: duration)
        if track != t {
            let changedSong = track?.id != t.id
            track = t
            rebuildSessions()
            if changedSong { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refreshSessions() } }
        }

        // Artwork (base64). Decode only when it changes.
        if let b64 = state["artworkData"] as? String, !b64.isEmpty {
            let key = "\(title)|\(b64.count)|\(b64.prefix(64))"
            if key != artworkKey {
                artworkKey = key
                if let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) {
                    artwork = NSImage(data: data)
                }
            }
        } else if !artworkKey.hasPrefix(title + "|") {
            artwork = nil
        }

        if bundle != iconBundle {
            iconBundle = bundle
            appIcon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
    }

    private func appName(_ bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return "" }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func currentPosition(playing: Bool, duration: Double) -> Double {
        var pos = elapsedBase
        if playing, let ts = timestampBase {
            pos += Date().timeIntervalSince(ts) * (rateBase > 0 ? rateBase : 1)
        }
        if duration > 0 { pos = min(pos, duration) }
        return max(0, pos)
    }

    private func tickPosition() {
        guard useAdapter, var t = track, t.playing else { return }
        let pos = currentPosition(playing: true, duration: t.duration)
        if abs(pos - t.position) >= 0.9 {
            t.position = pos
            track = t
        }
    }

    private func runAdapter(_ args: [String]) {
        guard let paths = adapterPaths() else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [paths.script, paths.framework] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    // MARK: - AppleScript fallback (Spotify & Apple Music)

    private func startAppleScript() {
        guard pollTimer == nil else { return }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(changed),
                        name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil)
        dnc.addObserver(self, selector: #selector(changed),
                        name: NSNotification.Name("com.apple.Music.playerInfo"), object: nil)
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    @objc private func changed() { poll() }

    private func isRunning(_ id: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    func poll() {
        guard !useAdapter, !busy else { return }
        let spotifyOn = isRunning(spotifyID)
        let musicOn = isRunning(musicID)
        if !spotifyOn && !musicOn {
            if track != nil { track = nil; artwork = nil; appIcon = nil; artworkKey = "" }
            return
        }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let spotify = spotifyOn ? self.readSpotify() : nil
            let music = musicOn ? self.readMusic() : nil
            let chosen: TrackInfo?
            if let s = spotify, s.playing { chosen = s }
            else if let m = music, m.playing { chosen = m }
            else { chosen = spotify ?? music }
            DispatchQueue.main.async {
                self.busy = false
                if self.track != chosen { self.track = chosen }
                self.updateScriptArtwork(for: chosen)
                // Fallback mode: Spotify and Music can both be slides.
                self.otherSessions = [spotify, music].compactMap { $0 }.filter { $0.id != chosen?.id }
                self.rebuildSessions()
            }
        }
    }

    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private func readSpotify() -> TrackInfo? {
        let src = """
        tell application id "com.spotify.client"
            set s to player state as string
            if s is "stopped" then return "stopped"
            set t to name of current track
            set a to artist of current track
            set d to (duration of current track) div 1000
            set p to (player position) div 1
            set u to artwork url of current track
            return s & "||" & t & "||" & a & "||" & d & "||" & p & "||" & u
        end tell
        """
        guard let out = run(src)?.stringValue, out != "stopped" else { return nil }
        let parts = out.components(separatedBy: "||")
        guard parts.count >= 6 else { return nil }
        return TrackInfo(title: parts[1], artist: parts[2], playing: parts[0] == "playing",
                         position: Double(parts[4]) ?? 0, duration: Double(parts[3]) ?? 0,
                         source: "spotify", artworkURL: parts[5], appBundleID: spotifyID)
    }

    private func readMusic() -> TrackInfo? {
        let src = """
        tell application id "com.apple.Music"
            set s to player state as string
            if s is "stopped" then return "stopped"
            set t to name of current track
            set a to artist of current track
            set d to (duration of current track) div 1
            set p to (player position) div 1
            return s & "||" & t & "||" & a & "||" & d & "||" & p
        end tell
        """
        guard let out = run(src)?.stringValue, out != "stopped" else { return nil }
        let parts = out.components(separatedBy: "||")
        guard parts.count >= 5 else { return nil }
        return TrackInfo(title: parts[1], artist: parts[2], playing: parts[0] == "playing",
                         position: Double(parts[4]) ?? 0, duration: Double(parts[3]) ?? 0,
                         source: "music", appBundleID: musicID)
    }

    private func updateScriptArtwork(for t: TrackInfo?) {
        guard let t else { artwork = nil; artworkKey = ""; appIcon = nil; return }
        if t.appBundleID != iconBundle {
            iconBundle = t.appBundleID
            appIcon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.appBundleID)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        let key = t.source + t.title + t.artist
        if key == artworkKey { return }
        artworkKey = key
        artwork = nil

        if t.source == "spotify", let url = URL(string: t.artworkURL), !t.artworkURL.isEmpty {
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let img = NSImage(data: data) else { return }
                DispatchQueue.main.async {
                    if self?.artworkKey == key { self?.artwork = img }
                }
            }.resume()
        } else if t.source == "music" {
            queue.async { [weak self] in
                let src = """
                tell application id "com.apple.Music"
                    try
                        return raw data of artwork 1 of current track
                    end try
                end tell
                """
                guard let data = self?.run(src)?.data, let img = NSImage(data: data) else { return }
                DispatchQueue.main.async {
                    if self?.artworkKey == key { self?.artwork = img }
                }
            }
        }
    }

    // MARK: - All sessions (slides)

    /// Asks the adapter, app by app, what each running media app is playing.
    /// (macOS keeps one song per app, so several tabs in one browser show as one.)
    func refreshSessions() {
        guard useAdapter, !sessionBusy, let paths = adapterPaths() else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var ids = Self.mediaApps.filter { running.contains($0) }
        if running.contains("com.apple.Safari") { ids.append("com.apple.WebKit.GPU") }
        guard !ids.isEmpty else { otherSessions = []; rebuildSessions(); return }
        sessionBusy = true
        queue.async { [weak self] in
            guard let self else { return }
            var found: [TrackInfo] = []
            var arts: [String: NSImage] = [:]
            for id in ids {
                for d in self.adapterGet(paths, bundleID: id) {
                    guard let title = d["title"] as? String, !title.isEmpty else { continue }
                    let bundle = (d["parentApplicationBundleIdentifier"] as? String) ?? (d["bundleIdentifier"] as? String) ?? id
                    let playing = d["playing"] as? Bool ?? false
                    let dur = (d["durationMicros"] as? Double ?? 0) / 1_000_000
                    var pos = (d["elapsedTimeMicros"] as? Double ?? 0) / 1_000_000
                    if playing, let ts = d["timestampEpochMicros"] as? Double {
                        pos += Date().timeIntervalSince1970 - ts / 1_000_000
                    }
                    if dur > 0 { pos = min(pos, dur) }
                    let t = TrackInfo(title: title, artist: (d["artist"] as? String) ?? (d["album"] as? String) ?? "",
                                      playing: playing, position: max(0, pos), duration: dur,
                                      source: "system", appBundleID: bundle)
                    if found.contains(where: { $0.id == t.id }) { continue }
                    found.append(t)
                    if let b64 = d["artworkData"] as? String, let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
                       let img = NSImage(data: data) {
                        arts[t.id] = img
                    }
                }
            }
            DispatchQueue.main.async {
                self.sessionBusy = false
                self.otherSessions = found
                for (k, v) in arts { self.artworks[k] = v }
                self.rebuildSessions()
            }
        }
    }

    private func adapterGet(_ paths: (script: String, framework: String), bundleID: String) -> [[String: Any]] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [paths.script, paths.framework, "get", "--bundle-id=\(bundleID)", "--micros"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        let obj = try? JSONSerialization.jsonObject(with: data)
        if let list = obj as? [[String: Any]] { return list }
        if let one = obj as? [String: Any] { return [one] }
        return []
    }

    /// The slides: what macOS calls "now playing" first, then every other app.
    private func rebuildSessions() {
        var list: [TrackInfo] = []
        if let t = track { list.append(t) }
        let others = otherSessions
            .filter { o in !list.contains { $0.id == o.id || $0.appBundleID == o.appBundleID } }
            .sorted { $0.playing && !$1.playing }
        list.append(contentsOf: others.prefix(5))
        if list != sessions { sessions = list }
        if let t = track, let a = artwork { artworks[t.id] = a }
        if pageID == nil || !list.contains(where: { $0.id == pageID }) { pageID = list.first?.id }
    }

    func artworkFor(_ s: TrackInfo) -> NSImage? {
        if s.id == track?.id, let a = artwork { return a }
        return artworks[s.id]
    }

    /// Safari plays through a helper; show it as Safari.
    private func realApp(_ bundleID: String) -> String {
        bundleID.hasPrefix("com.apple.WebKit") ? "com.apple.Safari" : bundleID
    }

    func icon(for bundleID: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: realApp(bundleID)).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    func appName(for bundleID: String) -> String { appName(realApp(bundleID)) }

    /// Apps that can be controlled directly with AppleScript, even when they aren't "now playing".
    private func scriptableID(_ bundle: String) -> String? {
        ["com.spotify.client", "com.apple.Music"].contains(bundle) ? bundle : nil
    }

    private func isPrimary(_ s: TrackInfo) -> Bool { track != nil && s.appBundleID == track?.appBundleID }

    /// True when the play/pause/skip buttons can control this slide.
    func canControl(_ s: TrackInfo) -> Bool { isPrimary(s) || scriptableID(s.appBundleID) != nil }

    func playPause(_ s: TrackInfo) {
        if isPrimary(s) { playPause(); return }
        if let id = scriptableID(s.appBundleID) { script(id, "playpause") } else { bringToFront(s) }
    }
    func next(_ s: TrackInfo) {
        if isPrimary(s) { next(); return }
        if let id = scriptableID(s.appBundleID) { script(id, "next track") }
    }
    func previous(_ s: TrackInfo) {
        if isPrimary(s) { previous(); return }
        if let id = scriptableID(s.appBundleID) { script(id, "previous track") }
    }

    /// Opens the app (e.g. the browser) so its audio can be paused there.
    func bringToFront(_ s: TrackInfo) {
        let id = s.appBundleID == "com.apple.WebKit.GPU" ? "com.apple.Safari" : s.appBundleID
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.activate()
    }

    private func script(_ id: String, _ command: String) {
        queue.async { [weak self] in
            _ = self?.run("tell application id \"\(id)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self?.refreshSessions()
                self?.poll()
            }
        }
    }

    // MARK: - Controls

    private func sendScript(_ command: String) {
        guard let t = track else { return }
        let id = t.source == "spotify" ? spotifyID : musicID
        queue.async { [weak self] in
            _ = self?.run("tell application id \"\(id)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.poll() }
        }
    }

    func playPause() {
        if var t = track {
            // Freeze/resume the local clock so the bar doesn't jump.
            if useAdapter {
                elapsedBase = currentPosition(playing: t.playing, duration: t.duration)
                timestampBase = Date()
            }
            t.playing.toggle()
            track = t
        }
        if useAdapter { runAdapter(["send", "2"]) } else { sendScript("playpause") }
    }

    func next() {
        if useAdapter { runAdapter(["send", "4"]) } else { sendScript("next track") }
    }

    func previous() {
        if useAdapter { runAdapter(["send", "5"]) } else { sendScript("previous track") }
    }
}
