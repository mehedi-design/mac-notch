import AppKit
import SwiftUI

enum NotchState: Equatable {
    case closed, open, peek
}

enum NotchTab: String, CaseIterable {
    case home, shelf, clipboard, calendar, menubar, note, prayer

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .calendar: return "calendar"
        case .menubar: return "menubar.rectangle"
        case .note: return "note.text"
        case .prayer: return "moon.stars.fill"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .calendar: return "Calendar"
        case .menubar: return "Hidden menu bar icons"
        case .note: return "Note"
        case .prayer: return "Prayer"
        }
    }
}

struct PeekMessage: Equatable {
    var icon: String
    var text: String
    var color: Color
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

    static let canvas = CGSize(width: 860, height: 340)
    static let wing: CGFloat = 38

    var openSettings: (() -> Void)?
    var requestClose: (() -> Void)?
    private var peekWork: DispatchWorkItem?

    var openSize: CGSize { CGSize(width: 720, height: 210 + extraHeight) }

    var peekSize: CGSize {
        CGSize(width: max(notchSize.width + 2 * Self.wing, 380), height: notchSize.height + 34)
    }

    func showPeek(_ message: PeekMessage, seconds: Double = 3.5) {
        guard state != .open else { return }
        peekWork?.cancel()
        peek = message
        state = .peek
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .peek else { return }
            self.state = .closed
            self.peek = nil
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
