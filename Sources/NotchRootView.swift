import SwiftUI
import UniformTypeIdentifiers

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = topRadius, b = bottomRadius
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchRootView: View {
    @ObservedObject var vm: NotchViewModel
    @EnvironmentObject var music: MusicService
    @EnvironmentObject var progress: ProgressCenter
    @EnvironmentObject var prayer: PrayerService
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var privacy: PrivacyMonitor
    @EnvironmentObject var keepAwake: KeepAwake
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var favorites: FavoritesStore
    @AppStorage("alwaysWings") private var alwaysWings = false
    @AppStorage("netSpeedWing") private var netSpeedWing = true

    private var wingsVisible: Bool {
        (music.track?.playing ?? false) || !progress.items.isEmpty || alwaysWings || netSpeedWing
            || privacy.cameraOn || privacy.micOn || keepAwake.isOn || timer.active
    }

    private var size: CGSize {
        switch vm.state {
        case .open: return vm.openSize
        case .peek: return vm.peekSize
        case .closed:
            let w = vm.notchSize.width + (wingsVisible ? 2 * NotchViewModel.wing : 0)
            return CGSize(width: w, height: vm.notchSize.height)
        }
    }

    private var ear: CGFloat { vm.state == .open ? 12 : 7 }
    private var bottom: CGFloat { vm.state == .open ? 22 : (vm.state == .peek ? 16 : 10) }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchShape(topRadius: ear, bottomRadius: bottom)
                    .fill(Color.black)
                    .frame(width: size.width + 2 * ear, height: size.height)
                    .shadow(color: .black.opacity(vm.state == .open ? 0.45 : 0), radius: 14, y: 6)

                content
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipped()
            }
            Spacer(minLength: 0)
        }
        .frame(width: NotchViewModel.canvas.width, height: NotchViewModel.canvas.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: vm.state)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: wingsVisible)
        .animation(.easeInOut(duration: 0.25), value: vm.extraHeight)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: vm.tab)
        .onDrop(of: [UTType.fileURL], isTargeted: $vm.dropTargeted) { providers in
            loadFiles(providers)
            return true
        }
        .onChange(of: vm.dropTargeted) { _, targeted in
            if targeted && vm.tab != .launcher { vm.tab = .shelf }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch vm.state {
        case .closed:
            if wingsVisible { ClosedWings(notchWidth: vm.notchSize.width, height: vm.notchSize.height) }
        case .peek:
            if let peek = vm.peek {
                VStack(spacing: 0) {
                    Spacer().frame(height: vm.notchSize.height)
                    if let n = peek.notif {
                        NotificationBanner(item: n)
                    } else if let level = peek.level {
                        HStack(spacing: 10) {
                            Image(systemName: peek.icon).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(peek.color).frame(width: 20)
                            ThinBar(value: level, color: peek.color).frame(height: 6)
                            Text("\(Int((level * 100).rounded()))").font(.system(size: 12, weight: .semibold))
                                .monospacedDigit().frame(width: 28, alignment: .trailing)
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 26)
                    } else if let url = peek.joinURL {
                        HStack(spacing: 9) {
                            Image(systemName: peek.icon).foregroundStyle(peek.color)
                            Text(peek.text).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 6)
                            Button {
                                NSWorkspace.shared.open(url)
                                vm.dismissPeek()
                            } label: {
                                Label("Join", systemImage: "video.fill").font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(Color.green.opacity(0.85), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Join meeting")
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 36)
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: peek.icon).foregroundStyle(peek.color)
                            Text(peek.text).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        }
                        .frame(height: 30)
                    }
                }
                .transition(.opacity)
            }
        case .open:
            OpenView(vm: vm)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }

    private func loadFiles(_ providers: [NSItemProvider]) {
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    if vm.tab == .launcher {
                        favorites.add([url])
                    } else {
                        shelf.addHere([url])
                        vm.tab = .shelf
                    }
                }
            }
        }
    }
}

// MARK: - Closed state side "wings"

struct ClosedWings: View {
    @AppStorage("showPrayer") private var showPrayer = true
    @AppStorage("netSpeedWing") private var netSpeedWing = true
    @EnvironmentObject var privacy: PrivacyMonitor
    @EnvironmentObject var keepAwake: KeepAwake
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var net: NetSpeedMonitor
    let notchWidth: CGFloat
    let height: CGFloat
    @EnvironmentObject var music: MusicService
    @EnvironmentObject var progress: ProgressCenter
    @EnvironmentObject var prayer: PrayerService

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: NotchViewModel.wing, height: height)
            Spacer().frame(width: notchWidth)
            right.frame(width: NotchViewModel.wing, height: height)
        }
    }

    @ViewBuilder private var left: some View {
        if timer.ringing {
            Image(systemName: "alarm.fill").font(.system(size: 12)).foregroundStyle(.orange)
                .symbolEffect(.pulse, options: .repeating)
        } else if timer.active {
            Image(systemName: timer.isPomodoro ? "brain.head.profile" : "timer")
                .font(.system(size: 11)).foregroundStyle(timer.mode == .focus ? Color.red : Color.orange)
        } else if let t = music.track, t.playing {
            ArtworkView(image: music.artwork ?? music.appIcon, size: 20, radius: 5)
        } else if keepAwake.isOn {
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 11)).foregroundStyle(.yellow)
        } else if showPrayer {
            Image(systemName: "moon.stars.fill").font(.system(size: 11)).foregroundStyle(.mint)
        } else {
            Image(systemName: "cpu").font(.system(size: 11)).foregroundStyle(.cyan)
        }
    }

    @ViewBuilder private var right: some View {
        if timer.active {
            Text(timer.ringing ? "Done" : TimerService.clock(timer.remaining))
                .font(.system(size: 10, weight: .bold)).monospacedDigit()
                .foregroundStyle(timer.ringing ? Color.orange : Color.white)
                .minimumScaleFactor(0.6).lineLimit(1)
        } else if privacy.cameraOn || privacy.micOn {
            HStack(spacing: 4) {
                if privacy.cameraOn { Circle().fill(Color.green).frame(width: 7, height: 7) }
                if privacy.micOn { Circle().fill(Color.orange).frame(width: 7, height: 7) }
            }
        } else if let item = progress.items.first {
            if let v = item.value {
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                    Circle().trim(from: 0, to: v).stroke(.green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
            } else {
                ProgressView().controlSize(.mini).tint(.green)
            }
        } else if let t = music.track, t.playing {
            Equalizer()
        } else if netSpeedWing {
            VStack(alignment: .trailing, spacing: -1) {
                Text("↑" + NetSpeedMonitor.format(net.up, short: true))
                Text("↓" + NetSpeedMonitor.format(net.down, short: true))
            }
            .font(.system(size: 8.5, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1).minimumScaleFactor(0.7)
        } else if showPrayer, let t = prayer.nextTime {
            Text(Fmt.short(t.timeIntervalSinceNow))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.mint)
        }
    }
}

struct Equalizer: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let h = 4 + 9 * abs(sin(t * (3.1 + Double(i) * 0.9) + Double(i)))
                    Capsule().fill(Color.green).frame(width: 2.5, height: h)
                }
            }
        }
        .frame(height: 14)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .bold))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
