import AppKit
import ApplicationServices

struct MenuBarItem: Identifiable {
    let id: String
    let element: AXUIElement
    let appName: String
    let bundleID: String
    let title: String
    let icon: NSImage?
    let symbol: String?
    let frame: CGRect
    let hidden: Bool
}

/// Lists the menu bar icons (status items) of every app, finds the ones that
/// macOS hid behind the notch, and lets you click them from the notch panel.
/// Needs Accessibility permission.
final class MenuBarItemsService: ObservableObject {
    @Published var items: [MenuBarItem] = []
    @Published var trusted = AXIsProcessTrusted()
    @Published var loading = false

    private var permissionTimer: Timer?

    var hiddenItems: [MenuBarItem] { items.filter(\.hidden) }

    func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        // macOS shows that prompt only sometimes (not once the app is already listed), so open the pane too.
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        permissionTimer?.invalidate()
        var tries = 0
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            tries += 1
            if AXIsProcessTrusted() {
                t.invalidate()
                self?.trusted = true
                self?.refresh()
            } else if tries > 120 {
                t.invalidate()
            }
        }
    }

    func refresh() {
        trusted = AXIsProcessTrusted()
        guard trusted, !loading else { return }
        loading = true

        let screen = NotchGeometry.notchScreen()
        let (notch, _) = NotchGeometry.notchSize(for: screen)
        let notchMaxX = screen.frame.midX + notch.width / 2
        // AX uses top-left origin coordinates measured from the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let screenTopAX = primaryHeight - screen.frame.maxY
        let screenMinX = screen.frame.minX, screenMaxX = screen.frame.maxX
        let me = ProcessInfo.processInfo.processIdentifier

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found: [MenuBarItem] = []
            for app in NSWorkspace.shared.runningApplications where app.processIdentifier != me {
                let axApp = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(axApp, 0.25)
                guard let bar = Self.attr(axApp, "AXExtrasMenuBar") else { continue }
                let barEl = bar as! AXUIElement
                guard let kids = Self.attr(barEl, kAXChildrenAttribute as String) as? [AXUIElement] else { continue }
                for (i, el) in kids.enumerated() {
                    guard let frame = Self.frame(of: el) else { continue }
                    // Only items in this screen's menu bar.
                    guard abs(frame.minY - screenTopAX) < 40 else { continue }
                    let title = (Self.attr(el, kAXTitleAttribute as String) as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? (Self.attr(el, kAXDescriptionAttribute as String) as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? (Self.attr(el, kAXHelpAttribute as String) as? String)
                        ?? app.localizedName ?? "Item"
                    let hidden = frame.midX < notchMaxX || frame.maxX <= screenMinX || frame.minX >= screenMaxX
                    found.append(MenuBarItem(
                        id: "\(app.processIdentifier)-\(i)", element: el,
                        appName: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "",
                        title: title, icon: app.icon, symbol: Self.symbol(for: title, bundle: app.bundleIdentifier ?? ""),
                        frame: frame, hidden: hidden))
                }
            }
            found.sort { $0.frame.minX < $1.frame.minX }
            DispatchQueue.main.async {
                self?.items = found
                self?.loading = false
            }
        }
    }

    /// Opens the item's menu, as if it were clicked in the menu bar.
    func press(_ item: MenuBarItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            if AXUIElementPerformAction(item.element, kAXPressAction as CFString) != .success {
                _ = AXUIElementPerformAction(item.element, "AXShowMenu" as CFString)
            }
        }
    }

    // MARK: AX helpers

    private static func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func frame(of el: AXUIElement) -> CGRect? {
        guard let p = attr(el, kAXPositionAttribute as String), let s = attr(el, kAXSizeAttribute as String) else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Nicer icons for system items that all belong to Control Center.
    private static func symbol(for title: String, bundle: String) -> String? {
        let t = title.lowercased()
        let map: [(String, String)] = [
            ("wi-fi", "wifi"), ("wifi", "wifi"), ("bluetooth", "dot.radiowaves.left.and.right"),
            ("battery", "battery.75"), ("sound", "speaker.wave.2.fill"), ("volume", "speaker.wave.2.fill"),
            ("control center", "switch.2"), ("clock", "clock"), ("spotlight", "magnifyingglass"),
            ("focus", "moon.fill"), ("siri", "waveform"), ("display", "display"),
            ("now playing", "play.circle"), ("screen mirroring", "rectangle.on.rectangle"),
            ("keyboard", "keyboard"), ("input", "character.bubble"), ("time machine", "clock.arrow.circlepath"),
            ("user", "person.crop.circle"), ("vpn", "lock.shield")
        ]
        let isSystem = bundle.hasPrefix("com.apple.")
        guard isSystem else { return nil }
        return map.first { t.contains($0.0) }?.1 ?? "menubar.rectangle"
    }
}
