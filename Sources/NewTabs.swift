import SwiftUI

// MARK: - Header bits

struct PrivacyDots: View {
    @EnvironmentObject var privacy: PrivacyMonitor

    var body: some View {
        HStack(spacing: 4) {
            if privacy.cameraOn {
                Image(systemName: "video.fill").font(.system(size: 10)).foregroundStyle(.green)
                    .help("Camera is on")
            }
            if privacy.micOn {
                Image(systemName: "mic.fill").font(.system(size: 10)).foregroundStyle(.orange)
                    .help(privacy.micApps.isEmpty ? "Microphone is on" : "Microphone: " + privacy.micApps.joined(separator: ", "))
            }
        }
    }
}

struct KeepAwakeButton: View {
    @EnvironmentObject var keepAwake: KeepAwake

    var body: some View {
        Menu {
            Button(keepAwake.isOn ? "Turn off" : "Keep awake until I turn it off") {
                if keepAwake.isOn { keepAwake.stop() } else { keepAwake.start(minutes: nil) }
            }
            Divider()
            Button("For 30 minutes") { keepAwake.start(minutes: 30) }
            Button("For 1 hour") { keepAwake.start(minutes: 60) }
            Button("For 2 hours") { keepAwake.start(minutes: 120) }
            Button("For 5 hours") { keepAwake.start(minutes: 300) }
        } label: {
            Image(systemName: keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 12))
                .foregroundStyle(keepAwake.isOn ? Color.yellow : Color.white.opacity(0.6))
        } primaryAction: {
            keepAwake.toggle()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 20)
        .help(helpText)
    }

    private var helpText: String {
        guard keepAwake.isOn else { return "Keep Mac awake (click), more options (hold)" }
        if let u = keepAwake.until { return "Mac stays awake until \(Fmt.time(u))" }
        return "Mac stays awake until you turn this off"
    }
}

// MARK: - Clipboard

struct ClipboardTab: View {
    @EnvironmentObject var clip: ClipboardHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                TextField("Search \(clip.items.count) copied items",
                          text: Binding(get: { clip.query }, set: { clip.query = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !clip.items.isEmpty {
                    Button("Clear all") { clip.clear() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))

            if !clip.enabled {
                Text("Clipboard history is off. Turn it on in Settings.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            } else if clip.filtered.isEmpty {
                Text(clip.items.isEmpty ? "Text you copy will appear here (the last 100). Click one to copy it again."
                                        : "No matches")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(clip.filtered) { item in
                            ClipRow(item: item, copied: clip.lastCopiedID == item.id)
                                .contentShape(Rectangle())
                                .onTapGesture { clip.copy(item) }
                                .contextMenu {
                                    Button("Copy") { clip.copy(item) }
                                    Button("Delete") { clip.remove(item) }
                                }
                        }
                    }
                }
            }
        }
    }
}

struct ClipRow: View {
    let item: ClipItem
    let copied: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                .font(.system(size: 10))
                .foregroundStyle(copied ? Color.green : Color.white.opacity(0.4))
                .frame(width: 14)
            Text(item.text.replacingOccurrences(of: "\n", with: " ⏎ ").trimmingCharacters(in: .whitespaces))
                .font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 6)
            Text(relative(item.date) + (item.app.map { " · " + $0 } ?? ""))
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.white.opacity(copied ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 7))
    }

    private func relative(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}

// MARK: - Calendar

struct CalendarTab: View {
    @EnvironmentObject var cal: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        if !cal.isConnected {
            VStack(alignment: .leading, spacing: 8) {
                Label(cal.status ?? "Google Calendar meetings", systemImage: "calendar")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.cyan)
                Text("Sign in with Google to see today's and tomorrow's meetings, join calls in one click and get a heads-up before they start.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Set up in Settings") { vm.openSettings?() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.cyan.opacity(0.25), in: Capsule())
            }
        } else if let status = cal.status, cal.items.isEmpty {
            Label(status, systemImage: "exclamationmark.triangle")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if cal.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "calendar.badge.checkmark").font(.system(size: 26)).foregroundStyle(.green)
                Text("Nothing coming up today or tomorrow").font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                if let status = cal.status {
                    Text(status).font(.system(size: 10)).foregroundStyle(.orange)
                }
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(cal.items) { item in AgendaRow(item: item) }
                    }
                }
            }
        }
    }
}

struct AgendaRow: View {
    let item: AgendaItem
    var now = Date()   // pass the time to keep the countdown ticking

    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2)
                .fill(item.color.map { Color(nsColor: $0) } ?? Color.cyan)
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let url = item.joinURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Join", systemImage: "video.fill").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.green.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if let badge = countdown {
                Text(badge).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(badge == "now" ? Color.green : Color.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var subtitle: String {
        var parts: [String] = []
        if let s = item.start {
            let day = Calendar.current.isDateInToday(s) ? "Today"
                : Calendar.current.isDateInTomorrow(s) ? "Tomorrow"
                : Fmt.longDate(s)
            if item.allDay {
                parts.append(day + " · all day")
            } else if let e = item.end {
                parts.append("\(day) · \(Fmt.time(s)) – \(Fmt.time(e))")
            } else {
                parts.append("\(day) · \(Fmt.time(s))")
            }
        }
        if let loc = item.location, item.joinURL == nil { parts.append(loc) }
        return parts.joined(separator: " · ")
    }

    private var countdown: String? {
        guard let s = item.start, !item.allDay else { return nil }
        let until = s.timeIntervalSince(now)
        if until <= 0 {
            if let e = item.end, e > now { return "now" }
            return nil
        }
        if until > 12 * 3600 { return nil }
        return "in " + Fmt.countdown(until)
    }
}

// MARK: - Hidden menu bar icons

struct MenuBarTab: View {
    @EnvironmentObject var menu: MenuBarItemsService
    @EnvironmentObject var vm: NotchViewModel
    @AppStorage("menuShowAll") private var showAll = false

    var body: some View {
        Group {
            if !menu.trusted {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Icons hidden behind the notch", systemImage: "menubar.rectangle")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.cyan)
                    Text("When your menu bar is full, macOS hides some icons behind the notch. NotchAll can show them here so you can click them. This needs Accessibility access.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Allow Accessibility access") { menu.requestPermission() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.25), in: Capsule())
                    Text("Turn on NotchAll in System Settings › Privacy & Security › Accessibility. After an update you may need to turn it off and on again.")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(showAll ? "All menu bar icons (\(menu.items.count))"
                                     : "Hidden behind the notch (\(menu.hiddenItems.count))")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                        Spacer()
                        Button(showAll ? "Show hidden only" : "Show all") { showAll.toggle() }
                        Button { menu.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    }
                    .buttonStyle(.plain).font(.system(size: 11))

                    let list = showAll ? menu.items : menu.hiddenItems
                    if menu.loading && menu.items.isEmpty {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    } else if list.isEmpty {
                        Text("Nothing is hidden behind the notch right now. 🎉")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(list) { item in
                                    MenuItemTile(item: item)
                                        .onTapGesture {
                                            vm.requestClose?()
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { menu.press(item) }
                                        }
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear { menu.refresh() }
    }
}

struct MenuItemTile: View {
    let item: MenuBarItem

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(item.hidden ? 0.1 : 0.05))
                if let sym = item.symbol {
                    Image(systemName: sym).font(.system(size: 17))
                } else if let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                } else {
                    Image(systemName: "app.dashed").font(.system(size: 17))
                }
            }
            .frame(width: 46, height: 46)
            Text(item.title).font(.system(size: 9)).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 64, height: 24, alignment: .top)
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(width: 66)
        .contentShape(Rectangle())
        .help(item.appName + (item.title == item.appName ? "" : " — " + item.title))
    }
}
