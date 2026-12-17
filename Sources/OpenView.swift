import SwiftUI
import QuickLookThumbnailing

struct OpenView: View {
    @ObservedObject var vm: NotchViewModel
    @AppStorage("showPrayer") private var showPrayer = true
    @EnvironmentObject var battery: BatteryMonitor
    @EnvironmentObject var progress: ProgressCenter

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: vm.notchSize.height)
            Group {
                switch vm.tab {
                case .home: HomeTab()
                case .shelf: ShelfTab(targeted: vm.dropTargeted)
                case .clipboard: ClipboardTab()
                case .calendar: CalendarTab()
                case .menubar: MenuBarTab()
                case .launcher: LauncherTab()
                case .timer: TimerTab()
                case .note: NoteTab()
                case .prayer: PrayerTab()
                case .notifications: NotificationsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 18)
            .padding(.top, 8)

            if !progress.items.isEmpty {
                ProgressList().padding(.horizontal, 18).padding(.bottom, 4)
            }
            Spacer().frame(height: 12)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(NotchTab.allCases.filter { $0 != .notifications && (showPrayer || $0 != .prayer) }, id: \.self) { tab in
                    Button {
                        vm.tab = tab
                    } label: {
                        Image(systemName: tab.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 26, height: 22)
                            .background(vm.tab == tab ? Color.white.opacity(0.18) : .clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(vm.tab == tab ? Color.white : Color.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help(tab.title)
                }
            }
            .padding(.leading, 18)
            Spacer(minLength: vm.notchSize.width + 10)
            HStack(spacing: 10) {
                PrivacyDots()
                NotificationBell(vm: vm)
                KeepAwakeButton()
                BatteryBadge()
                Menu {
                    Button("Settings…") { vm.openSettings?() }
                    Button("About NotchAll") { vm.openAbout?() }
                    Divider()
                    Button("Quit NotchAll") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 22)
            }
            .padding(.trailing, 18)
        }
    }
}

struct BatteryBadge: View {
    @EnvironmentObject var battery: BatteryMonitor

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 4) {
                Text("\(battery.percent)%").font(.system(size: 11, weight: .semibold))
                Image(systemName: icon).foregroundStyle(color)
            }
        }
    }

    private var icon: String {
        if battery.charging { return "battery.100.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    private var color: Color {
        if battery.charging || battery.onAC { return .green }
        return battery.percent <= 20 ? .red : .white
    }
}

// MARK: - Cards

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct HomeTab: View {
    @AppStorage("showPrayer") private var showPrayer = true

    var body: some View {
        HStack(spacing: 10) {
            MusicCard().frame(width: showPrayer ? 270 : 330)
            if showPrayer { PrayerCard().frame(width: 140) }
            StatsCard()
        }
    }
}

struct MusicCard: View {
    @EnvironmentObject var music: MusicService

    var body: some View {
        if music.sessions.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        ArtworkView(image: nil, size: 40, radius: 9)
                        Text("Nothing playing").font(.system(size: 13, weight: .semibold))
                    }
                    Text("Play music or a video in any app: Spotify, Music, YouTube in Chrome or Safari…")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            GeometryReader { g in
                ZStack(alignment: .bottom) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(music.sessions) { s in
                                MusicSlide(session: s)
                                    .frame(width: g.size.width, height: g.size.height)
                                    .id(s.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: Binding(get: { music.pageID }, set: { music.pageID = $0 }))

                    if music.sessions.count > 1 { pager }
                }
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var index: Int { music.sessions.firstIndex { $0.id == music.pageID } ?? 0 }

    private func go(_ delta: Int) {
        let n = music.sessions.count
        guard n > 1 else { return }
        let i = (index + delta + n) % n
        withAnimation(.easeInOut(duration: 0.25)) { music.pageID = music.sessions[i].id }
    }

    private var pager: some View {
        HStack(spacing: 8) {
            Button { go(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)) }
            ForEach(music.sessions.indices, id: \.self) { i in
                Circle().fill(i == index ? Color.white : Color.white.opacity(0.3)).frame(width: 5, height: 5)
                    .onTapGesture { withAnimation { music.pageID = music.sessions[i].id } }
            }
            Button { go(1) } label: { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.7))
        .padding(.bottom, 5)
    }
}

/// One song or video, from one app.
struct MusicSlide: View {
    let session: TrackInfo
    @EnvironmentObject var music: MusicService

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(image: music.artworkFor(session) ?? music.icon(for: session.appBundleID), size: 74, radius: 12)
                .overlay(alignment: .bottomTrailing) {
                    if let icon = music.icon(for: session.appBundleID), music.artworkFor(session) != nil {
                        Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                            .shadow(color: .black.opacity(0.5), radius: 2)
                            .offset(x: 6, y: 6)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(session.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                ThinBar(value: session.duration > 0 ? session.position / session.duration : 0, color: .white)
                    .frame(height: 3)
                    .padding(.top, 2)
                if music.canControl(session) {
                    HStack(spacing: 16) {
                        ControlButton(icon: "backward.fill") { music.previous(session) }
                        ControlButton(icon: session.playing ? "pause.fill" : "play.fill", size: 18) { music.playPause(session) }
                        ControlButton(icon: "forward.fill") { music.next(session) }
                    }
                    .padding(.top, 2)
                } else {
                    Button { music.bringToFront(session) } label: {
                        Label("Open \(music.appName(for: session.appBundleID)) to control", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    .help("macOS only lets one app at a time take play/pause commands. Open it to pause or switch.")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        let app = music.appName(for: session.appBundleID)
        let parts = [session.artist, app].filter { !$0.isEmpty }
        return (session.playing ? "" : "Paused · ") + parts.joined(separator: " · ")
    }
}

struct ControlButton: View {
    let icon: String
    var size: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ThinBar: View {
    var value: Double
    var color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(color).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
    }
}

struct PrayerCard: View {
    @EnvironmentObject var prayer: PrayerService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        Card {
            if let next = prayer.next, let t = prayer.nextTime {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Next prayer", systemImage: "moon.stars.fill")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.mint)
                    Text(next.name).font(.system(size: 17, weight: .bold)).padding(.top, 2)
                    Text(Fmt.time(t)).font(.system(size: 20, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.7).lineLimit(1)
                    Text("in \(Fmt.countdown(t.timeIntervalSinceNow))")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                    Spacer(minLength: 0)
                    Text(prayer.location.placeName).font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
            } else {
                NoLocationView(compact: true)
            }
        }
    }
}

struct NoLocationView: View {
    var compact = false
    @EnvironmentObject var prayer: PrayerService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Prayer times", systemImage: "location.slash.fill")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.mint)
            Text(prayer.location.denied
                 ? "Location is off. Allow it or type your city."
                 : "Finding your location…")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            Button(compact ? "Set city" : "Set location in Settings") { vm.openSettings?() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.mint.opacity(0.25), in: Capsule())
        }
    }
}

struct StatsCard: View {
    @EnvironmentObject var stats: SystemStats
    @EnvironmentObject var battery: BatteryMonitor
    @EnvironmentObject var net: NetSpeedMonitor

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: "network").font(.system(size: 10)).foregroundStyle(.cyan)
                    Text("↓ " + NetSpeedMonitor.format(net.down)).font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Text("↑ " + NetSpeedMonitor.format(net.up)).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .monospacedDigit()
                StatRow(icon: "cpu", title: "CPU", value: "\(Int(stats.cpu * 100))%",
                        fraction: stats.cpu, color: stats.cpu > 0.8 ? .red : .cyan)
                StatRow(icon: "memorychip", title: "RAM",
                        value: "\(Fmt.gb(stats.ramUsed)) / \(Fmt.gb(stats.ramTotal)) GB",
                        fraction: stats.ramTotal > 0 ? stats.ramUsed / stats.ramTotal : 0,
                        color: stats.ramUsed / max(1, stats.ramTotal) > 0.85 ? .red : .purple)
                if battery.hasBattery {
                    StatRow(icon: battery.charging ? "bolt.fill" : "battery.75",
                            title: battery.charging ? "Charging" : "Battery",
                            value: "\(battery.percent)%",
                            fraction: Double(battery.percent) / 100,
                            color: battery.percent <= 20 && !battery.onAC ? .red : .green)
                }
            }
        }
    }
}

struct StatRow: View {
    let icon: String
    let title: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10)).foregroundStyle(color)
                Text(title).font(.system(size: 11, weight: .medium))
                Spacer()
                Text(value).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            ThinBar(value: fraction, color: color).frame(height: 4)
        }
    }
}

struct ProgressList: View {
    @EnvironmentObject var progress: ProgressCenter

    var body: some View {
        VStack(spacing: 6) {
            ForEach(progress.items.prefix(2)) { item in
                HStack(spacing: 8) {
                    Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        .frame(width: 200, alignment: .leading)
                    if let v = item.value {
                        ThinBar(value: v, color: .green).frame(height: 5)
                        Text("\(Int(v * 100))%").font(.system(size: 11, weight: .semibold))
                            .frame(width: 40, alignment: .trailing)
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(.green)
                    }
                    if !item.detail.isEmpty {
                        Text(item.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1).frame(width: 130, alignment: .trailing)
                    }
                }
                .frame(height: 20)
            }
        }
    }
}

// MARK: - Shelf

struct ShelfTab: View {
    var targeted: Bool
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        if shelf.items.isEmpty || targeted {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(targeted ? Color.green : Color.white.opacity(0.3))
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 24))
                        Text(targeted ? "Drop to add" : "Drag files here")
                            .font(.system(size: 13, weight: .medium))
                        if !targeted {
                            Text("Drag them out again anywhere, any time")
                                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .foregroundStyle(targeted ? Color.green : Color.white.opacity(0.75))
                }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Shelf · \(shelf.items.count) file\(shelf.items.count == 1 ? "" : "s")").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button { shelf.airDrop(shelf.items) } label: {
                        Label("AirDrop", systemImage: "airplayaudio")
                    }
                    Button { shelf.clear() } label: {
                        Label("Clear", systemImage: "trash")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items, id: \.self) { url in
                            ShelfItemView(url: url)
                        }
                    }
                }
            }
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: shelf.thumbs[url] ?? NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if shelf.hovered == url {
                    Button { shelf.remove(url) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                            .foregroundStyle(Color.white, Color.black.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                }
            }
            Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                .frame(width: 76)
        }
        .frame(width: 80)
        .onHover { h in if h { shelf.hovered = url } else if shelf.hovered == url { shelf.hovered = nil } }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { shelf.open(url) }
            Button("Show in Finder") { shelf.reveal(url) }
            Button("AirDrop") { shelf.airDrop([url]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .task(id: url) { await shelf.loadThumb(url) }
    }

}

// MARK: - Note

struct NoteTab: View {
    @AppStorage("quickNote") private var note = ""
    @EnvironmentObject var notes: NotesSync

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $note)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .onChange(of: note) { _, text in notes.textChanged(text) }
                if note.isEmpty {
                    Text("Jot something down…")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 12) {
                Toggle(isOn: Binding(get: { notes.autoSave }, set: { notes.autoSave = $0 })) {
                    Text("Auto-save to Notes").font(.system(size: 11))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help("Saves this note to the Notes app a few seconds after you stop typing")

                Text(notes.status.isEmpty ? "\(note.count) characters" : notes.status)
                    .font(.system(size: 10)).lineLimit(1)
                    .foregroundStyle(notes.status.hasPrefix("Couldn't") ? Color.orange : Color.white.opacity(0.45))
                    .help(notes.status)
                Spacer()
                if !notes.autoSave {
                    Button { notes.saveNow(note) } label: { Label("Save to Notes", systemImage: "square.and.arrow.down") }
                        .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || notes.working)
                }
                Button { notes.openInNotes() } label: { Label("Open", systemImage: "note.text") }
                    .help("Open in the Notes app")
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(note, forType: .string)
                } label: { Label("Copy", systemImage: "doc.on.doc") }
                Button {
                    notes.startNewNote()
                    note = ""
                } label: { Label("New", systemImage: "square.and.pencil") }
                    .help("Start a new note. The old one stays in Notes if it was saved.")
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
        }
    }
}

// MARK: - Prayer

struct PrayerTab: View {
    @EnvironmentObject var prayer: PrayerService

    var body: some View {
        if prayer.times.isEmpty {
            NoLocationView()
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Fmt.longDate(Date())).font(.system(size: 12, weight: .semibold))
                Text("· \(Fmt.hijriDate(Date()))").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                Spacer()
                Label(prayer.location.placeName, systemImage: "location.fill")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
            HStack(spacing: 8) {
                ForEach(Prayer.allCases, id: \.self) { p in
                    let isNext = p == prayer.next
                    VStack(spacing: 5) {
                        Image(systemName: icon(p)).font(.system(size: 14))
                            .foregroundStyle(isNext ? Color.black : Color.mint)
                        Text(p.name).font(.system(size: 12, weight: .semibold))
                        Text(prayer.times[p].map { Fmt.time($0) } ?? "--")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(isNext ? Color.black : Color.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(isNext ? Color.mint : Color.white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            Text("\(prayer.next?.name ?? "") in \(Fmt.countdown(prayer.nextTime?.timeIntervalSinceNow ?? 0)) · \(prayer.method.title) · \(prayer.hanafi ? "Hanafi" : "Standard") Asr")
                .lineLimit(1)
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
        }
    }

    private func icon(_ p: Prayer) -> String {
        switch p {
        case .fajr: return "sun.haze.fill"
        case .sunrise: return "sunrise.fill"
        case .dhuhr: return "sun.max.fill"
        case .asr: return "sun.min.fill"
        case .maghrib: return "sunset.fill"
        case .isha: return "moon.fill"
        }
    }
}
