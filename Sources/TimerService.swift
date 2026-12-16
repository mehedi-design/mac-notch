import AppKit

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

    /// Called when the alarm starts ringing (to open the notch) and when it stops.
    var onRing: (() -> Void)?
    var onStopRinging: (() -> Void)?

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
        lastMinutes = minutes
        start(mode: .timer, seconds: Double(minutes) * 60)
    }

    func startPomodoro() {
        start(mode: .focus, seconds: 25 * 60)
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
        let s = NSSound(named: NSSound.Name("Glass")) ?? NSSound(named: NSSound.Name("Ping"))
        sound = s
        playOnce()
        // Repeat the chime until stopped (gives up after 10 minutes).
        ringTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { [weak self] t in
            guard let self, self.ringing else { t.invalidate(); return }
            if let st = self.ringStarted, Date().timeIntervalSince(st) > 600 { self.stopRinging(); return }
            self.playOnce()
        }
        RunLoop.main.add(ringTimer!, forMode: .common)
        onRing?()
    }

    private func playOnce() {
        sound?.stop()
        sound?.play()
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
            let long = pomodorosDone > 0 && pomodorosDone % 4 == 0
            start(mode: long ? .longBreak : .shortBreak, seconds: long ? 15 * 60 : 5 * 60)
        default:
            start(mode: .focus, seconds: 25 * 60)
        }
    }

    func snooze() {
        stopRinging()
        start(mode: mode == .timer ? .timer : mode, seconds: 5 * 60)
    }
}
