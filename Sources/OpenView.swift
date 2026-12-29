import SwiftUI
import UniformTypeIdentifiers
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
        .overlay(alignment: .bottom) {
            if let n = vm.inlineNotif {
                NotificationBanner(item: n)
                    .padding(.bottom, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(white: 0.14))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.1), lineWidth: 1))
                            .shadow(color: .black.opacity(0.6), radius: 16, y: 6)
                    )
                    .frame(maxWidth: 560)
                    .padding(.bottom, 14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vm.tab = .notifications
                        vm.inlineNotif = nil
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: vm.inlineNotif)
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
            MeetingsCard().frame(width: showPrayer ? 350 : 440)
            if showPrayer { PrayerCard().frame(width: 140) }
            StatsCard()
        }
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

/// Today's and tomorrow's meetings, with how long until the next one.
struct MeetingsCard: View {
    @EnvironmentObject var cal: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        Card {
            if !cal.isConnected {
                VStack(alignment: .leading, spacing: 8) {
                    Text(cal.status ?? "Google Calendar not connected").font(.system(size: 13, weight: .semibold))
                    Button("Set up in Settings") { vm.openSettings?() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.25), in: Capsule())
                }
            } else {
                TimelineView(.periodic(from: .now, by: 15)) { time in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(cal.status ?? GoogleCalendarAPI.headline(cal.items, now: time.date))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(cal.status == nil ? Color.cyan : Color.orange)
                            .lineLimit(1)
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(cal.items) { item in AgendaRow(item: item, now: time.date) }
                            }
                        }
                    }
                }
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

    private let columns = [GridItem(.adaptive(minimum: 78, maximum: 92), spacing: 8, alignment: .top)]

    var body: some View {
        if shelf.isEmpty && shelf.openFolder == nil {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(targeted ? Color.green : Color.white.opacity(0.3))
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 24))
                        Text(targeted ? "Drop to add" : "Drag files here")
                            .font(.system(size: 13, weight: .medium))
                        if !targeted {
                            Text("Drag them out again anywhere, any time. Make folders to keep them tidy.")
                                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .foregroundStyle(targeted ? Color.green : Color.white.opacity(0.75))
                }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                header
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        if shelf.openFolder == nil {
                            ForEach(shelf.folders) { folder in
                                ShelfFolderTile(folder: folder)
                            }
                        }
                        ForEach(shelf.visibleItems, id: \.self) { url in
                            ShelfItemView(url: url)
                        }
                    }
                    .padding(.bottom, 4)
                    if let f = shelf.openFolder, f.paths.isEmpty {
                        Text("This folder is empty. Drop files here, or drag them onto the folder.")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.green, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if !shelf.selection.isEmpty {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                Text("\(shelf.selection.count) selected").font(.system(size: 11, weight: .semibold))
                Button(shelf.selection.count == shelf.visibleItems.count ? "Select none" : "Select all") {
                    if shelf.selection.count == shelf.visibleItems.count { shelf.clearSelection() } else { shelf.selectAll() }
                }
                .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Menu {
                    ForEach(shelf.folders.filter { $0.id != shelf.openFolderID }) { f in
                        Button(f.name) { shelf.moveSelection(toFolder: f.id) }
                    }
                    if !shelf.folders.isEmpty { Divider() }
                    Button("New folder with these…") {
                        _ = shelf.newFolder(with: shelf.selectedURLs)
                        shelf.clearSelection()
                    }
                    if shelf.openFolderID != nil {
                        Button("Move out to the Shelf") {
                            shelf.moveToTop(shelf.selectedURLs)
                            shelf.clearSelection()
                        }
                    }
                } label: {
                    Label("Move to", systemImage: "folder")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Button { shelf.airDrop(shelf.selectedURLs) } label: { Label("AirDrop", systemImage: "airplayaudio") }
                Button { shelf.copyToPasteboard(shelf.selectedURLs) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .help("Copy the files, then paste them in Finder or any app")
                Button { shelf.remove(shelf.selectedURLs) } label: { Label("Remove", systemImage: "trash") }
                Button { shelf.clearSelection() } label: { Text("Done").fontWeight(.semibold) }
            } else if let f = shelf.openFolder {
                Button { shelf.openFolderView(nil) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        Text("Shelf")
                    }
                }
                Image(systemName: "folder.fill").foregroundStyle(Color(nsColor: ShelfFolder.colors[f.colorIndex % ShelfFolder.colors.count]))
                Text("\(f.name) · \(f.paths.count) file\(f.paths.count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer()
                Button { shelf.airDrop(f.urls) } label: { Label("AirDrop", systemImage: "airplayaudio") }
                Button { shelf.startRename(f.id) } label: { Label("Rename", systemImage: "pencil") }
            } else {
                Text("Shelf · \(shelf.totalCount) file\(shelf.totalCount == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { _ = shelf.newFolder() } label: { Label("New folder", systemImage: "folder.badge.plus") }
                Button { shelf.sortByType() } label: { Label("Sort", systemImage: "square.grid.3x1.folder.badge.plus") }
                    .help("Sort loose files into folders by type")
                    .disabled(shelf.items.isEmpty)
                Button { shelf.airDrop(shelf.items + shelf.folders.flatMap(\.urls)) } label: {
                    Label("AirDrop", systemImage: "airplayaudio")
                }
                Button { shelf.clear() } label: { Label("Clear", systemImage: "trash") }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .overlay {
            if shelf.renamingID != nil, shelf.openFolder?.id == shelf.renamingID {
                renameField.frame(maxWidth: .infinity, alignment: .leading).background(Color.black)
            }
        }
    }

    private var renameField: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill").font(.system(size: 11))
            TextField("Folder name", text: Binding(get: { shelf.renameText }, set: { shelf.renameText = $0 }))
                .textFieldStyle(.plain).font(.system(size: 12, weight: .semibold))
                .onSubmit { shelf.commitRename() }
            Button("Done") { shelf.commitRename() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct ShelfFolderTile: View {
    let folder: ShelfFolder
    @EnvironmentObject var shelf: ShelfStore

    private var color: Color { Color(nsColor: ShelfFolder.colors[folder.colorIndex % ShelfFolder.colors.count]) }
    private var isDropTarget: Bool { shelf.dropFolderID == folder.id }

    private var dropBinding: Binding<Bool> {
        Binding(get: { shelf.dropFolderID == folder.id }, set: { on in
            if on {
                shelf.dropFolderID = folder.id
            } else if shelf.dropFolderID == folder.id {
                shelf.dropFolderID = nil
            }
        })
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Image(systemName: "folder.fill")
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 60, height: 50)
                    .foregroundStyle(color.gradient)
                    .shadow(color: color.opacity(0.35), radius: isDropTarget ? 10 : 4, y: 2)
                // up to three small previews peeking out of the folder
                HStack(spacing: -10) {
                    ForEach(Array(folder.urls.prefix(3).enumerated()), id: \.offset) { i, url in
                        Image(nsImage: shelf.thumbs[url] ?? NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 20, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                            .rotationEffect(.degrees(Double(i - 1) * 8))
                            .task(id: url) { await shelf.loadThumb(url) }
                    }
                }
                .offset(y: 4)
                Text("\(folder.paths.count)")
                    .font(.system(size: 9, weight: .bold)).monospacedDigit()
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .offset(x: 22, y: 16)
            }
            .frame(width: 66, height: 62)
            .scaleEffect(isDropTarget ? 1.1 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isDropTarget)

            if shelf.renamingID == folder.id && shelf.openFolderID == nil {
                TextField("Name", text: Binding(get: { shelf.renameText }, set: { shelf.renameText = $0 }))
                    .textFieldStyle(.plain).font(.system(size: 10, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                    .frame(width: 78)
                    .onSubmit { shelf.commitRename() }
            } else {
                Text(folder.name).font(.system(size: 10, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .frame(width: 78)
            }
        }
        .frame(width: 82)
        .contentShape(Rectangle())
        .onTapGesture { shelf.openFolderView(folder.id) }
        .onDrop(of: [UTType.fileURL], isTargeted: dropBinding) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        let urls = shelf.selection.contains(url) ? shelf.selectedURLs : [url]
                        shelf.move(urls, toFolder: folder.id)
                        shelf.selection.subtract(urls)
                    }
                }
            }
            return true
        }
        .contextMenu {
            Button("Open") { shelf.openFolderView(folder.id) }
            Button("Rename") { shelf.startRename(folder.id) }
            Menu("Color") {
                ForEach(0..<ShelfFolder.colors.count, id: \.self) { i in
                    Button(["Blue", "Teal", "Green", "Yellow", "Orange", "Pink", "Purple", "Gray"][i]) { shelf.setColor(folder.id, i) }
                }
            }
            Button("AirDrop all") { shelf.airDrop(folder.urls) }
            Divider()
            Button("Ungroup (put files back on the Shelf)") { shelf.ungroup(folder.id) }
            Button("Remove folder and its files from the Shelf") { shelf.deleteFolder(folder.id) }
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    @EnvironmentObject var shelf: ShelfStore

    private var isSelected: Bool { shelf.selection.contains(url) }

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: shelf.thumbs[url] ?? NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(3)
                    .background(isSelected ? Color.accentColor.opacity(0.35) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2))
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                        .foregroundStyle(Color.white, Color.accentColor)
                        .offset(x: 2, y: -2)
                } else if shelf.hovered == url && shelf.selection.isEmpty {
                    Button { shelf.remove(url) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                            .foregroundStyle(Color.white, Color.black.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                }
            }
            Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                .frame(width: 78)
        }
        .frame(width: 82)
        .onHover { h in if h { shelf.hovered = url } else if shelf.hovered == url { shelf.hovered = nil } }
        .contentShape(Rectangle())
        .gesture(TapGesture(count: 2).onEnded { shelf.open(url) }
            .exclusively(before: TapGesture().onEnded { shelf.tap(url) }))
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            let targets = shelf.targets(for: url)
            let n = targets.count
            if n == 1 {
                Button("Open") { shelf.open(url) }
                Button("Show in Finder") { shelf.reveal(url) }
            }
            Button(n > 1 ? "AirDrop \(n) files" : "AirDrop") { shelf.airDrop(targets) }
            Button(n > 1 ? "Copy \(n) files" : "Copy file") { shelf.copyToPasteboard(targets) }
            Divider()
            Menu(n > 1 ? "Move \(n) files to folder" : "Move to folder") {
                ForEach(shelf.folders.filter { $0.id != shelf.openFolderID }) { f in
                    Button(f.name) {
                        shelf.move(targets, toFolder: f.id)
                        shelf.selection.subtract(targets)
                    }
                }
                if !shelf.folders.isEmpty { Divider() }
                Button("New folder…") {
                    _ = shelf.newFolder(with: targets)
                    shelf.selection.subtract(targets)
                }
            }
            if shelf.openFolderID != nil {
                Button("Move out to the Shelf") {
                    shelf.moveToTop(targets)
                    shelf.selection.subtract(targets)
                }
            }
            Divider()
            if n == 1 && !shelf.selection.contains(url) {
                Button("Select") { shelf.selection.insert(url) }
            }
            Button("Select all") { shelf.selectAll() }
            Button(n > 1 ? "Remove \(n) files" : (shelf.openFolderID == nil ? "Remove from Shelf" : "Remove from folder")) {
                shelf.remove(targets)
            }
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
