import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// A transparent panel sitting over the notch. While closed it ignores
/// the mouse so the menu bar keeps working; a light poll of the mouse
/// position opens it when the pointer (or a dragged file) reaches the notch.
final class NotchWindowController {
    let panel: NotchPanel
    let vm: NotchViewModel
    private var screen: NSScreen
    private var timer: Timer?
    private var leaveStart: Date?
    private var hoverTicks = 0

    init<Content: View>(vm: NotchViewModel, root: Content) {
        self.vm = vm
        self.screen = NotchGeometry.notchScreen()

        panel = NotchPanel(contentRect: .zero,
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true

        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: NotchViewModel.canvas)
        panel.contentView = host

        position()
        panel.orderFrontRegardless()
        vm.requestClose = { [weak self] in self?.close() }
        vm.openNow = { [weak self] in self?.open() }

        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.position()
        }
    }

    func position() {
        screen = NotchGeometry.notchScreen()
        let (size, has) = NotchGeometry.notchSize(for: screen)
        vm.notchSize = size
        vm.hasNotch = has
        let f = screen.frame
        let c = NotchViewModel.canvas
        panel.setFrame(NSRect(x: f.midX - c.width / 2, y: f.maxY - c.height, width: c.width, height: c.height),
                       display: true)
    }

    private func rect(width: CGFloat, height: CGFloat) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - width / 2, y: f.maxY - height, width: width, height: height)
    }

    private func tick() {
        let p = NSEvent.mouseLocation
        switch vm.state {
        case .closed, .peek:
            // A Join banner takes clicks instead of opening the panel on hover.
            let joining = vm.state == .peek && vm.peek?.joinURL != nil
            let overBanner = joining && rect(width: vm.peekSize.width, height: vm.peekSize.height).contains(p)
            if panel.ignoresMouseEvents == overBanner { panel.ignoresMouseEvents = !overBanner }
            // A click beside "Join" makes the panel key; give the keyboard back once the pointer leaves.
            if panel.isKeyWindow, !overBanner, NSEvent.pressedMouseButtons == 0 { handBackKeyboard() }
            if joining {
                hoverTicks = 0
                return
            }
            let hot = vm.peek?.notif != nil
                ? rect(width: vm.peekSize.width, height: vm.peekSize.height).insetBy(dx: 0, dy: -6)
                : rect(width: vm.notchSize.width + 2 * NotchViewModel.wing,
                       height: vm.notchSize.height).insetBy(dx: 0, dy: -6)
            if hot.contains(p) {
                hoverTicks += 1
                if hoverTicks >= 2 { open() }
            } else {
                hoverTicks = 0
            }
        case .open:
            let r = rect(width: vm.openSize.width + 24, height: vm.openSize.height + 14)
            if r.contains(p) || vm.pinned {
                leaveStart = nil
            } else if let s = leaveStart {
                if Date().timeIntervalSince(s) > 0.35 { close() }
            } else {
                leaveStart = Date()
            }
        }
    }

    func open() {
        hoverTicks = 0
        leaveStart = nil
        if vm.peek?.notif != nil { vm.tab = .notifications }
        vm.peek = nil
        vm.state = .open
        panel.ignoresMouseEvents = false
    }

    func close() {
        leaveStart = nil
        vm.state = .closed
        vm.dropTargeted = false
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow { handBackKeyboard() }
    }

    /// Hand the keyboard back to the app the user was in.
    private func handBackKeyboard() {
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }
}
