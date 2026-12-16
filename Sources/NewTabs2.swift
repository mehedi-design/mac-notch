import SwiftUI

// MARK: - Timer & Pomodoro

struct TimerTab: View {
    @EnvironmentObject var timer: TimerService

    var body: some View {
        if timer.ringing {
            ringingView
        } else if timer.active {
            runningView
        } else {
            startView
        }
    }

    private var startView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 8) {
                ForEach([1, 3, 5, 10, 15, 30, 45, 60], id: \.self) { m in
                    Button { timer.startTimer(minutes: m) } label: {
                        Text(m < 60 ? "\(m)m" : "1h")
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                Button { timer.startPomodoro() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "brain.head.profile").foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Start Pomodoro").font(.system(size: 13, weight: .bold))
                            Text("25 min focus · 5 min break · long break after 4")
                                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.red.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                Text("The alarm keeps ringing until you press Stop.")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    .frame(width: 150, alignment: .leading)
            }
        }
    }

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
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 8) {
                Text(timer.title).font(.system(size: 18, weight: .bold))
                if timer.isPomodoro {
                    Text("\(timer.pomodorosDone) focus session\(timer.pomodorosDone == 1 ? "" : "s") done")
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

    private var ringingView: some View {
        HStack(spacing: 18) {
            Image(systemName: "alarm.fill").font(.system(size: 46)).foregroundStyle(.orange)
                .symbolEffect(.bounce, options: .repeating)
            VStack(alignment: .leading, spacing: 6) {
                Text(ringTitle).font(.system(size: 20, weight: .bold))
                Text(ringSubtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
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
