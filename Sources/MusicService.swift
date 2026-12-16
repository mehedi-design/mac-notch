import AppKit

struct TrackInfo: Equatable {
    var title = ""
    var artist = ""
    var playing = false
    var position: Double = 0
    var duration: Double = 0
    var source = ""          // "spotify" or "music"
    var artworkURL = ""
}

/// Reads Spotify / Apple Music through AppleScript and their
/// distributed notifications. (Apple blocks the private now-playing
/// API for other apps, so browser audio such as YouTube is not shown.)
final class MusicService: NSObject, ObservableObject {
    @Published var track: TrackInfo?
    @Published var artwork: NSImage?

    private var artworkKey = ""
    private var timer: Timer?
    private let queue = DispatchQueue(label: "notchall.music")
    private var busy = false

    private let spotifyID = "com.spotify.client"
    private let musicID = "com.apple.Music"

    override init() {
        super.init()
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(changed),
                        name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil)
        dnc.addObserver(self, selector: #selector(changed),
                        name: NSNotification.Name("com.apple.Music.playerInfo"), object: nil)
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    @objc private func changed() { poll() }

    private func isRunning(_ id: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    func poll() {
        if busy { return }
        let spotifyOn = isRunning(spotifyID)
        let musicOn = isRunning(musicID)
        if !spotifyOn && !musicOn {
            if track != nil { track = nil; artwork = nil; artworkKey = "" }
            return
        }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            var spotify: TrackInfo? = nil
            var music: TrackInfo? = nil
            if spotifyOn { spotify = self.readSpotify() }
            if musicOn { music = self.readMusic() }

            let chosen: TrackInfo?
            if let s = spotify, s.playing { chosen = s }
            else if let m = music, m.playing { chosen = m }
            else { chosen = spotify ?? music }

            DispatchQueue.main.async {
                self.busy = false
                if self.track != chosen { self.track = chosen }
                self.updateArtwork(for: chosen)
            }
        }
    }

    // MARK: AppleScript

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
                         source: "spotify", artworkURL: parts[5])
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
                         source: "music")
    }

    private func updateArtwork(for t: TrackInfo?) {
        guard let t else { artwork = nil; artworkKey = ""; return }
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

    // MARK: controls

    private func send(_ command: String) {
        guard let t = track else { return }
        let id = t.source == "spotify" ? spotifyID : musicID
        queue.async { [weak self] in
            _ = self?.run("tell application id \"\(id)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.poll() }
        }
    }

    func playPause() {
        track?.playing.toggle()
        send("playpause")
    }
    func next() { send("next track") }
    func previous() { send("previous track") }
}
