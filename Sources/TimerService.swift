import AppKit
import UniformTypeIdentifiers

/// Countdown timer and Pomodoro. When time is up an alarm rings, and keeps
/// ringing, until you press Stop (or Snooze).
final class TimerService: ObservableObject {
    enum Mode: String { case timer, focus, shortBreak, longBreak }

    @Published var mode: Mode = .timer
    @Published var running = false
    @Published var ringing = false
    @Published var remaining: TimeInterval = 0
    @Published var total: TimeInterval = 0
    @Published var pomodorosDone = 0
    @Published var lastMinutes = 25
    /// What the timer is for, e.g. "Call the client" or "Export the reel".
    @Published var label = ""

    // Pomodoro lengths, chosen by the user (saved).
    var focusMinutes: Int { max(1, UserDefaults.standard.object(forKey: "pomoFocus") as? Int ?? 25) }
    var shortBreakMinutes: Int { max(1, UserDefaults.standard.object(forKey: "pomoShort") as? Int ?? 5) }
    var longBreakMinutes: Int { max(1, UserDefaults.standard.object(forKey: "pomoLong") as? Int ?? 15) }
    var sessionsBeforeLong: Int { max(1, UserDefaults.standard.object(forKey: "pomoEvery") as? Int ?? 4) }

    /// Called when the alarm starts ringing (to open the notch) and when it stops.
    var onRing: (() -> Void)?
    var onStopRinging: (() -> Void)?

    // MARK: alarm sound

    static let builtInSounds = ["Glass", "Ping", "Hero", "Funk", "Submarine", "Purr", "Sosumi",
                                "Blow", "Bottle", "Frog", "Morse", "Pop", "Tink", "Basso"]

    /// A built-in sound name, or the path of the user's own file.
    @Published var alarmSound: String = UserDefaults.standard.string(forKey: "alarmSound") ?? "Glass" {
        didSet { UserDefaults.standard.set(alarmSound, forKey: "alarmSound") }
    }
    @Published var customSounds: [URL] = []
    private var previewSound: NSSound?

    var alarmSoundName: String {
        alarmSound.hasPrefix("/") ? URL(fileURLWithPath: alarmSound).deletingPathExtension().lastPathComponent : alarmSound
    }

    private var soundsFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        let dir = base.appendingPathComponent("NotchAll/Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func loadCustomSounds() {
        let exts = ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac"]
        customSounds = ((try? FileManager.default.contentsOfDirectory(at: soundsFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if alarmSound.hasPrefix("/") && !FileManager.default.fileExists(atPath: alarmSound) { alarmSound = "Glass" }
    }

    /// Lets the user choose an audio file (a song, a recording, an MP3…). It is copied
    /// into NotchAll's folder so it keeps working if the original is moved.
    func addCustomSound() {
        let panel = NSOpenPanel()
        panel.title = "Choose an alarm sound"
        panel.prompt = "Use as alarm"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let src = panel.url else { return }
        var dest = soundsFolder.appendingPathComponent(src.lastPathComponent)
        if FileManager.default.fileExists(atPath: dest.path) {
            dest = soundsFolder.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent)-\(Int(Date().timeIntervalSince1970)).\(src.pathExtension)")
        }
        do {
            try FileManager.default.copyItem(at: src, to: dest)
            loadCustomSounds()
            alarmSound = dest.path
            preview()
        } catch {
            NSSound.beep()
        }
    }

    func removeCustomSound(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        if alarmSound == url.path { alarmSound = "Glass" }
        loadCustomSounds()
    }

    private func makeSound() -> NSSound? {
        if alarmSound.hasPrefix("/"), let s = NSSound(contentsOf: URL(fileURLWithPath: alarmSound), byReference: true) {
            return s
        }
        return NSSound(named: NSSound.Name(alarmSound)) ?? NSSound(named: NSSound.Name("Glass"))
    }

    func preview() {
        previewSound?.stop()
        previewSound = makeSound()
        previewSound?.play()
        // Long files (songs) only play a few seconds as a preview.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.previewSound?.stop() }
    }

    func togglePreview() {
        if previewSound?.isPlaying == true { previewSound?.stop() } else { preview() }
    }

    init() { loadCustomSounds() }

    private var endDate: Date?
    private var tick: Timer?
    private var sound: NSSound?
    private var ringTimer: Timer?
    private var ringStarted: Date?

    var isPomodoro: Bool { mode != .timer }
    var active: Bool { running || ringing || remaining > 0 }

    var title: String {
        switch mode {
        case .timer: return "Timer"
        case .focus: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }

    var fraction: Double { total > 0 ? max(0, min(1, 1 - remaining / total)) : 0 }

    static func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.up)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    // MARK: controls

    func startTimer(minutes: Int) {
        guard minutes > 0 else { return }
        lastMinutes = minutes
        start(mode: .timer, seconds: Double(minutes) * 60)
    }

    func startPomodoro() {
        pomodorosDone = 0
        start(mode: .focus, seconds: Double(focusMinutes) * 60)
    }

    private func start(mode: Mode, seconds: TimeInterval) {
        stopRinging()
        self.mode = mode
        total = seconds
        remaining = seconds
        resume()
    }

    func resume() {
        guard remaining > 0 else { return }
        endDate = Date().addingTimeInterval(remaining)
        running = true
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(tick!, forMode: .common)
    }

    func pause() {
        update()
        running = false
        tick?.invalidate()
        tick = nil
    }

    func add(minutes: Int) {
        if ringing { stopRinging() }
        remaining += Double(minutes) * 60
        total += Double(minutes) * 60
        if running { endDate = Date().addingTimeInterval(remaining) } else { resume() }
    }

    func reset() {
        stopRinging()
        label = ""
        tick?.invalidate()
        tick = nil
        running = false
        remaining = 0
        total = 0
        mode = .timer
        pomodorosDone = 0
    }

    private func update() {
        guard running, let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        if remaining <= 0 { finished() }
    }

    private func finished() {
        tick?.invalidate()
        tick = nil
        running = false
        remaining = 0
        if mode == .focus { pomodorosDone += 1 }
        ring()
    }

    // MARK: alarm

    private func ring() {
        ringing = true
        ringStarted = Date()
        previewSound?.stop()
        sound = makeSound()
        sound?.loops = true          // keeps ringing (or the song keeps playing) until Stop
        sound?.play()
        // Safety: stop by itself after 10 minutes if nobody is at the Mac.
        ringTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self, self.ringing else { t.invalidate(); return }
            if let st = self.ringStarted, Date().timeIntervalSince(st) > 600 { self.stopRinging(); return }
            if self.sound?.isPlaying == false { self.sound?.play() }
        }
        RunLoop.main.add(ringTimer!, forMode: .common)
        onRing?()
    }

    func stopRinging() {
        let was = ringing
        ringing = false
        ringTimer?.invalidate()
        ringTimer = nil
        sound?.stop()
        if was { onStopRinging?() }
    }

    /// Stop the alarm. In Pomodoro, go on to the next phase.
    func stop() {
        stopRinging()
        guard isPomodoro else { reset(); return }
        switch mode {
        case .focus:
            let long = pomodorosDone > 0 && pomodorosDone % sessionsBeforeLong == 0
            start(mode: long ? .longBreak : .shortBreak,
                  seconds: Double(long ? longBreakMinutes : shortBreakMinutes) * 60)
        default:
            start(mode: .focus, seconds: Double(focusMinutes) * 60)
        }
    }

    func snooze() {
        stopRinging()
        start(mode: mode == .timer ? .timer : mode, seconds: 5 * 60)
    }
}
