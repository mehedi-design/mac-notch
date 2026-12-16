import AppKit
import SwiftUI
import Combine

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
        controller = NotchWindowController(vm: vm, root: root)

        vm.openSettings = { [weak self] in self?.showSettings() }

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
            guard let self else { return }
            let color = item.color.map { Color(nsColor: $0) } ?? .cyan
            if item.isReminder {
                self.vm.showPeek(PeekMessage(icon: "checklist", text: "Reminder: \(item.title)", color: color), seconds: 8)
            } else if now {
                self.vm.showPeek(PeekMessage(icon: item.joinURL != nil ? "video.fill" : "calendar",
                                             text: "Starting now: \(item.title)", color: color), seconds: 8)
            } else if let s = item.start {
                self.vm.showPeek(PeekMessage(icon: item.joinURL != nil ? "video.fill" : "calendar",
                                             text: "\(item.title) in \(Fmt.countdown(s.timeIntervalSinceNow))", color: color), seconds: 8)
            }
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

    func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(model: settingsModel)
                .environmentObject(prayer)
                .environmentObject(clipboard)
                .environmentObject(calendar)
                .environmentObject(menuItems)
                .environmentObject(location)
                .environmentObject(updater)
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
