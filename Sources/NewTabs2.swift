import SwiftUI

// MARK: - Timer & Pomodoro

struct TimerTab: View {
    @EnvironmentObject var timer: TimerService
    @AppStorage("customHours") private var customHours = 0
    @AppStorage("customMinutes") private var customMinutes = 20
    @AppStorage("pomoFocus") private var pomoFocus = 25
    @AppStorage("pomoShort") private var pomoShort = 5
    @AppStorage("pomoLong") private var pomoLong = 15
    @AppStorage("pomoEvery") private var pomoEvery = 4

    var body: some View {
        if timer.ringing {
            ringingView
        } else if timer.active {
            runningView
        } else {
            startView
        }
    }

    // MARK: start

    private var startView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.cursor").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                TextField("What is it for? (e.g. Call the client, Export the reel, Take medicine)",
                          text: Binding(get: { timer.label }, set: { timer.label = String($0.prefix(80)) }))
                    .textFieldStyle(.plain).font(.system(size: 12))
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            // Timer: quick presets + your own time
            HStack(spacing: 6) {
                Image(systemName: "timer").font(.system(size: 12)).foregroundStyle(.orange).frame(width: 16)
                ForEach([5, 10, 15, 30, 60], id: \.self) { m in
                    Button { timer.startTimer(minutes: m) } label: {
                        Text(m < 60 ? "\(m)m" : "1h").font(.system(size: 11, weight: .bold))
                            .frame(width: 36, height: 26)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
                Divider().frame(height: 20).overlay(Color.white.opacity(0.2))
                MiniStepper(value: $customHours, range: 0...23, step: 1, suffix: "h")
                MiniStepper(value: $customMinutes, range: 0...59, step: 1, suffix: "m")
                Spacer(minLength: 4)
                StartButton(title: "Start timer", color: .orange) {
                    timer.startTimer(minutes: customHours * 60 + customMinutes)
                }
                .disabled(customHours * 60 + customMinutes == 0)
            }

            // Pomodoro: your own lengths
            HStack(spacing: 6) {
                Image(systemName: "brain.head.profile").font(.system(size: 12)).foregroundStyle(.red).frame(width: 16)
                Text("Focus").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                MiniStepper(value: $pomoFocus, range: 1...180, step: 5, suffix: "m")
                Text("Break").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                MiniStepper(value: $pomoShort, range: 1...60, step: 1, suffix: "m")
                Text("Long").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                MiniStepper(value: $pomoLong, range: 1...90, step: 5, suffix: "m")
                Text("after").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                MiniStepper(value: $pomoEvery, range: 1...12, step: 1, suffix: "")
                Spacer(minLength: 4)
                StartButton(title: "Start Pomodoro", color: .red) { timer.startPomodoro() }
            }

            HStack(spacing: 8) {
                Text("The alarm keeps ringing until you press Stop.")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                Spacer()
                AlarmSoundMenu()
            }
        }
    }

    // MARK: running

    private var runningView: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: timer.fraction)
                    .stroke(timer.mode == .focus ? Color.red : (timer.isPomodoro ? Color.green : Color.orange),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(TimerService.clock(timer.remaining))
                    .font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6).padding(.horizontal, 8)
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 7) {
                Text(timer.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                Text(timer.label.isEmpty ? (timer.isPomodoro ? "Stay focused" : "Timer running") : timer.label)
                    .font(.system(size: 18, weight: .bold)).lineLimit(2)
                if timer.isPomodoro {
                    Text("\(timer.pomodorosDone) focus session\(timer.pomodorosDone == 1 ? "" : "s") done · long break after \(timer.sessionsBeforeLong)")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
                HStack(spacing: 8) {
                    PillButton(title: timer.running ? "Pause" : "Resume", icon: timer.running ? "pause.fill" : "play.fill", color: .white) {
                        timer.running ? timer.pause() : timer.resume()
                    }
                    PillButton(title: "+1 min", icon: "plus", color: .white) { timer.add(minutes: 1) }
                    PillButton(title: "+5 min", icon: "plus", color: .white) { timer.add(minutes: 5) }
                    PillButton(title: "Cancel", icon: "xmark", color: .red) { timer.reset() }
                }
            }
            Spacer()
        }
    }

    // MARK: ringing

    private var ringingView: some View {
        HStack(spacing: 18) {
            Image(systemName: "alarm.fill").font(.system(size: 46)).foregroundStyle(.orange)
                .symbolEffect(.bounce, options: .repeating)
            VStack(alignment: .leading, spacing: 6) {
                Text(ringTitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                Text(timer.label.isEmpty ? ringSubtitle : timer.label)
                    .font(.system(size: 20, weight: .bold)).lineLimit(2)
                HStack(spacing: 10) {
                    Button { timer.stop() } label: {
                        Text(timer.isPomodoro ? "Stop & start next" : "Stop")
                            .font(.system(size: 14, weight: .bold))
                            .padding(.horizontal, 22).padding(.vertical, 9)
                            .background(Color.orange, in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    PillButton(title: "Snooze 5 min", icon: "zzz", color: .white) { timer.snooze() }
                    if timer.isPomodoro {
                        PillButton(title: "End Pomodoro", icon: "xmark", color: .red) { timer.reset() }
                    }
                }
            }
            Spacer()
        }
    }

    private var ringTitle: String {
        switch timer.mode {
        case .timer: return "Time's up!"
        case .focus: return "Focus session done!"
        case .shortBreak, .longBreak: return "Break is over"
        }
    }

    private var ringSubtitle: String {
        switch timer.mode {
        case .timer: return "Your timer has finished."
        case .focus: return "Great work. Time for a break."
        case .shortBreak, .longBreak: return "Ready for the next focus session?"
        }
    }
}

/// A compact "− 25m +" control.
struct MiniStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let suffix: String

    var body: some View {
        HStack(spacing: 0) {
            Button { value = max(range.lowerBound, value - step) } label: {
                Image(systemName: "minus").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 24)
            }
            Text("\(value)\(suffix)").font(.system(size: 11, weight: .bold)).monospacedDigit()
                .frame(minWidth: 26)
            Button { value = min(range.upperBound, value + step) } label: {
                Image(systemName: "plus").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 24)
            }
        }
        .buttonStyle(.plain)
        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct StartButton: View {
    let title: String
    let color: Color
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 11).frame(height: 26)
                .background(color.opacity(enabled ? 0.9 : 0.3), in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

struct PillButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(color.opacity(0.14), in: Capsule())
                .foregroundStyle(color == .white ? Color.white : color)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Favorite apps & folders

struct LauncherTab: View {
    @EnvironmentObject var fav: FavoritesStore
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Favorites").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { fav.pick() } label: { Label("Add", systemImage: "plus") }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
            }
            if fav.items.isEmpty || vm.dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .foregroundStyle(vm.dropTargeted ? Color.green : Color.white.opacity(0.3))
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "square.grid.2x2").font(.system(size: 22))
                            Text(vm.dropTargeted ? "Drop to add" : "Drag apps or folders here, or click Add")
                                .font(.system(size: 12, weight: .medium))
                            if !vm.dropTargeted {
                                Text("Open them with one click from the notch")
                                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        .foregroundStyle(vm.dropTargeted ? Color.green : Color.white.opacity(0.75))
                    }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(fav.items, id: \.self) { url in
                            VStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 46, height: 46)
                                Text(fav.name(url)).font(.system(size: 10)).lineLimit(1)
                                    .frame(width: 70)
                            }
                            .frame(width: 74, height: 76)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                fav.open(url)
                                vm.requestClose?()
                            }
                            .contextMenu {
                                Button("Open") { fav.open(url) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Divider()
                                Button("Move left") { fav.move(url, by: -1) }
                                Button("Move right") { fav.move(url, by: 1) }
                                Divider()
                                Button("Remove from Favorites") { fav.remove(url) }
                            }
                            .help(url.path)
                        }
                    }
                }
            }
        }
    }
}

/// Pick the alarm sound: a built-in macOS sound or your own audio file.
struct AlarmSoundMenu: View {
    @EnvironmentObject var timer: TimerService

    var body: some View {
        Menu {
            Section("Built-in sounds") {
                ForEach(TimerService.builtInSounds, id: \.self) { name in
                    Button {
                        timer.alarmSound = name
                        timer.preview()
                    } label: {
                        if timer.alarmSound == name { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
            if !timer.customSounds.isEmpty {
                Section("Your sounds") {
                    ForEach(timer.customSounds, id: \.self) { url in
                        Button {
                            timer.alarmSound = url.path
                            timer.preview()
                        } label: {
                            let n = url.deletingPathExtension().lastPathComponent
                            if timer.alarmSound == url.path { Label(n, systemImage: "checkmark") } else { Text(n) }
                        }
                    }
                }
            }
            Divider()
            Button("Add your own sound…") { timer.addCustomSound() }
            Button("Play / stop preview") { timer.togglePreview() }
            if !timer.customSounds.isEmpty {
                Menu("Remove a sound") {
                    ForEach(timer.customSounds, id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { timer.removeCustomSound(url) }
                    }
                }
            }
        } label: {
            Label("Sound: \(timer.alarmSoundName)", systemImage: "bell.fill")
                .font(.system(size: 10, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
