import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let vm = NotchViewModel()
    let music = MusicService()
    let location = LocationService()
    lazy var prayer = PrayerService(location: location)
    let stats = SystemStats()
    let battery = BatteryMonitor()
    let progress = ProgressCenter()
    let shelf = ShelfStore()
    let updater = Updater()
    let keepAwake = KeepAwake()
    let privacy = PrivacyMonitor()
    let screenshots = ScreenshotWatcher()
    let clipboard = ClipboardHistory()
    let calendar = CalendarService()
    let menuItems = MenuBarItemsService()
    let notesSync = NotesSync()
    let timer = TimerService()
    let hud = HUDMonitor()
    let favorites = FavoritesStore()
    let net = NetSpeedMonitor()
    let notifications = NotificationFeed()
    private var aboutWindow: NSWindow?
    private var notifQueue: [NotifItem] = []
    private var notifShowing = false

    /// Shows queued notifications one after another as banners.
    private func showNextNotification() {
        guard !notifShowing, !notifQueue.isEmpty else { return }
        let item = notifQueue.removeFirst()
        notifShowing = true
        if vm.state == .open {
            vm.showInline(item)
        } else {
            vm.showPeek(PeekMessage(icon: "bell.fill", text: item.headline, color: .white, notif: item), seconds: 5.5)
        }
        let hold = notifQueue.isEmpty ? 5.5 : 3.5
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in
            self?.notifShowing = false
            self?.showNextNotification()
        }
    }
    let settingsModel = SettingsModel()

    private var controller: NotchWindowController?
    private var settingsWindow: NSWindow?
    private var bag = Set<AnyCancellable>()

    private func enabled(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let root = NotchRootView(vm: vm)
            .environmentObject(vm)
            .environmentObject(music)
            .environmentObject(prayer)
            .environmentObject(location)
            .environmentObject(stats)
            .environmentObject(battery)
            .environmentObject(progress)
            .environmentObject(shelf)
            .environmentObject(keepAwake)
            .environmentObject(privacy)
            .environmentObject(clipboard)
            .environmentObject(calendar)
            .environmentObject(menuItems)
            .environmentObject(notesSync)
            .environmentObject(timer)
            .environmentObject(favorites)
            .environmentObject(net)
            .environmentObject(notifications)
        controller = NotchWindowController(vm: vm, root: root)

        vm.openSettings = { [weak self] in self?.showSettings() }
        vm.openAbout = { [weak self] in self?.showAbout() }

        notifications.onNew = { [weak self] items in
            guard let self, self.notifications.enabled else { return }
            self.notifQueue.append(contentsOf: items.reversed()) // oldest first
            if self.notifQueue.count > 5 { self.notifQueue = Array(self.notifQueue.suffix(5)) }
            self.showNextNotification()
        }
        notifications.start()

        timer.onRing = { [weak self] in
            guard let self else { return }
            self.vm.tab = .timer
            self.vm.pinned = true
            self.vm.openNow?()
        }
        timer.onStopRinging = { [weak self] in self?.vm.pinned = false }

        hud.onChange = { [weak self] kind, level, muted in
            guard let self else { return }
            switch kind {
            case .brightness:
                let icon = level < 0.33 ? "sun.min.fill" : "sun.max.fill"
                self.vm.showPeek(PeekMessage(icon: icon, text: "Brightness", color: .yellow, level: level), seconds: 1.4)
            case .volume, .mute:
                let icon = muted || level <= 0.001 ? "speaker.slash.fill"
                    : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
                self.vm.showPeek(PeekMessage(icon: icon, text: "Volume", color: muted ? .gray : .white,
                                             level: muted ? 0 : level), seconds: 1.4)
            }
        }

        location.onChange = { [weak self] in self?.prayer.refresh() }
        location.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.prayer.objectWillChange.send() } }
            .store(in: &bag)

        battery.onEvent = { [weak self] event in
            guard let self, self.enabled("batteryAlerts") else { return }
            switch event {
            case .plugged(let p):
                self.vm.showPeek(PeekMessage(icon: "bolt.fill", text: "Charging · \(p)%", color: .green))
            case .unplugged(let p):
                self.vm.showPeek(PeekMessage(icon: "powerplug", text: "On battery · \(p)%", color: .orange))
            case .low(let p):
                self.vm.showPeek(PeekMessage(icon: "battery.25", text: "Battery low · \(p)% — plug in soon", color: .red), seconds: 6)
            case .full:
                self.vm.showPeek(PeekMessage(icon: "battery.100.bolt", text: "Fully charged", color: .green))
            }
        }

        prayer.onAlert = { [weak self] p in
            guard let self, self.enabled("prayerAlerts"), self.enabled("showPrayer") else { return }
            self.vm.showPeek(PeekMessage(icon: "moon.stars.fill", text: "It's time for \(p.name)", color: .mint), seconds: 8)
        }

        progress.onFinish = { [weak self] title in
            self?.vm.showPeek(PeekMessage(icon: "checkmark.circle.fill", text: "Done: \(title)", color: .green))
        }

        vm.$state
            .removeDuplicates()
            .sink { [weak self] st in
                guard let self else { return }
                self.music.panelOpen = (st == .open)
                if st == .open { self.music.refreshSessions() }
            }
            .store(in: &bag)

        progress.$items
            .map { CGFloat(min($0.count, 2)) * 26 }
            .removeDuplicates()
            .sink { [weak self] h in self?.vm.extraHeight = h }
            .store(in: &bag)

        privacy.onStart = { [weak self] cam, mic, apps in
            guard let self, self.enabled("privacyAlerts") else { return }
            let who = apps.isEmpty ? "" : " · " + apps.joined(separator: ", ")
            if cam && mic {
                self.vm.showPeek(PeekMessage(icon: "video.fill", text: "Camera & microphone on" + who, color: .green))
            } else if cam {
                self.vm.showPeek(PeekMessage(icon: "video.fill", text: "Camera is on", color: .green))
            } else {
                self.vm.showPeek(PeekMessage(icon: "mic.fill", text: "Microphone in use" + who, color: .orange))
            }
        }

        screenshots.onNew = { [weak self] url in
            guard let self else { return }
            self.shelf.add([url])
            let isVideo = ["mov", "mp4"].contains(url.pathExtension.lowercased())
            self.vm.showPeek(PeekMessage(icon: isVideo ? "record.circle" : "camera.viewfinder",
                                         text: (isVideo ? "Recording" : "Screenshot") + " added to Shelf — drag it anywhere",
                                         color: .cyan))
        }

        calendar.onSoon = { [weak self] item, now in
            guard let self else { return false }
            let text: String
            if now {
                text = "Starting now: \(item.title)"
            } else {
                text = "\(item.title) in \(Fmt.countdown(item.start?.timeIntervalSinceNow ?? 0))"
            }
            return self.vm.showPeek(PeekMessage(icon: item.joinURL != nil ? "video.fill" : "calendar", text: text,
                                                color: item.color.map { Color(nsColor: $0) } ?? .cyan,
                                                joinURL: item.joinURL),
                                    seconds: item.joinURL != nil ? 30 : 8, keepIfBlocked: false)
        }

        updater.onAvailable = { [weak self] v in
            self?.vm.showPeek(PeekMessage(icon: "arrow.down.circle.fill", text: "NotchAll \(v) is available — see Settings", color: .cyan), seconds: 6)
        }
        updater.start()

        if UserDefaults.standard.bool(forKey: "justUpdated") {
            UserDefaults.standard.set(false, forKey: "justUpdated")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                self.vm.showPeek(PeekMessage(icon: "sparkles", text: "Updated to NotchAll \(self.updater.currentVersion)", color: .cyan))
            }
        } else if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.vm.showPeek(PeekMessage(icon: "hand.wave.fill", text: "NotchAll is running — hover the notch", color: .cyan), seconds: 5)
            }
        }
    }

    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: s) else { return }
        progress.handle(url: url)
    }

    func showAbout() {
        if aboutWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 520),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "About NotchAll"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: AboutView(version: updater.currentVersion))
            w.center()
            aboutWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    /// NotchAll has no menu bar, so ⌘X/C/V/A need a hidden Edit menu to work in Settings.
    private func installEditMenu() {
        guard NSApp.mainMenu == nil else { return }
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        NSApp.mainMenu = main
    }

    func showSettings() {
        installEditMenu()
        if settingsWindow == nil {
            let view = SettingsView(model: settingsModel)
                .environmentObject(prayer)
                .environmentObject(clipboard)
                .environmentObject(calendar)
                .environmentObject(menuItems)
                .environmentObject(location)
                .environmentObject(updater)
                .environmentObject(notifications)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 700),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "NotchAll Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: view)
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
