import AppKit
import SwiftUI

enum NotchState: Equatable {
    case closed, open, peek
}

enum NotchTab: String, CaseIterable {
    case home, shelf, clipboard, calendar, menubar, launcher, timer, note, prayer, notifications

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .calendar: return "calendar"
        case .menubar: return "menubar.rectangle"
        case .launcher: return "square.grid.2x2.fill"
        case .timer: return "timer"
        case .note: return "note.text"
        case .prayer: return "moon.stars.fill"
        case .notifications: return "bell.fill"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .calendar: return "Calendar"
        case .menubar: return "Hidden menu bar icons"
        case .launcher: return "Favorite apps & folders"
        case .timer: return "Timer & Pomodoro"
        case .note: return "Note"
        case .prayer: return "Prayer"
        case .notifications: return "Notifications"
        }
    }
}

struct PeekMessage: Equatable {
    var icon: String
    var text: String
    var color: Color
    var level: Double? = nil     // shows a bar (volume / brightness)
    var notif: NotifItem? = nil  // shows a notification banner
    var joinURL: URL? = nil      // shows a meeting banner with a Join button
}

enum NotchGeometry {
    static func notchScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Size of the real notch, or a fake one on screens without a notch.
    static func notchSize(for s: NSScreen) -> (CGSize, Bool) {
        if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            return (CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top), true)
        }
        let menuBar = max(24, s.frame.maxY - s.visibleFrame.maxY)
        return (CGSize(width: 190, height: menuBar), false)
    }
}

final class NotchViewModel: ObservableObject {
    @Published var state: NotchState = .closed
    @Published var tab: NotchTab = .home
    @Published var peek: PeekMessage?
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var hasNotch = true
    @Published var extraHeight: CGFloat = 0
    @Published var dropTargeted = false
    /// While true the panel stays open even when the mouse leaves (alarm ringing).
    @Published var pinned = false

    static let canvas = CGSize(width: 920, height: 450)
    static let wing: CGFloat = 38

    var openSettings: (() -> Void)?
    var requestClose: (() -> Void)?
    var openAbout: (() -> Void)?
    private var peekWork: DispatchWorkItem?
    private var held: [(PeekMessage, Double)] = []   // blocked by a Join banner, shown after it

    var openSize: CGSize {
        let tabExtra: CGFloat = tab == .shelf ? 100 : (tab == .notifications ? 70 : 0)
        return CGSize(width: 780, height: 210 + extraHeight + tabExtra)
    }

    /// A notification shown inside the open panel (when the notch is already open).
    @Published var inlineNotif: NotifItem?
    private var inlineWork: DispatchWorkItem?

    func showInline(_ item: NotifItem, seconds: Double = 4.5) {
        inlineWork?.cancel()
        inlineNotif = item
        let work = DispatchWorkItem { [weak self] in self?.inlineNotif = nil }
        inlineWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    var peekSize: CGSize {
        if peek?.notif != nil {
            return CGSize(width: max(notchSize.width + 2 * Self.wing, 540), height: notchSize.height + 82)
        }
        if peek?.level != nil {
            return CGSize(width: max(notchSize.width + 2 * Self.wing, 340), height: notchSize.height + 30)
        }
        if peek?.joinURL != nil {
            return CGSize(width: max(notchSize.width + 2 * Self.wing, 420), height: notchSize.height + 44)
        }
        return CGSize(width: max(notchSize.width + 2 * Self.wing, 380), height: notchSize.height + 34)
    }

    var openNow: (() -> Void)?

    /// False when it wasn't shown: the panel is open, or a meeting's Join banner is up.
    /// Blocked by a banner, it is shown afterwards (volume / brightness bars excepted);
    /// pass `keepIfBlocked: false` if the caller offers it again itself.
    @discardableResult
    func showPeek(_ message: PeekMessage, seconds: Double = 3.5, keepIfBlocked: Bool = true) -> Bool {
        guard state != .open else { return false }
        if peek?.joinURL != nil {
            if keepIfBlocked, message.level == nil { held = Array((held + [(message, seconds)]).suffix(10)) }
            return false
        }
        peekWork?.cancel()
        peek = message
        state = .peek
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .peek else { return }
            self.dismissPeek()
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        return true
    }

    func dismissPeek() {
        peekWork?.cancel()
        peek = nil
        if state == .peek { state = .closed }
        if state == .closed, !held.isEmpty {
            let (message, seconds) = held.removeFirst()
            showPeek(message, seconds: seconds)
        }
    }
}
