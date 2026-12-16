import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac (and its display) awake, like `caffeinate -d`.
final class KeepAwake: ObservableObject {
    @Published var isOn = false
    @Published var until: Date?

    private var assertionID: IOPMAssertionID = 0
    private var timer: Timer?

    func toggle() {
        if isOn { stop() } else { start(minutes: nil) }
    }

    /// nil minutes = until turned off.
    func start(minutes: Int?) {
        stop()
        let reason = "NotchAll: keep Mac awake" as CFString
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 reason, &assertionID)
        guard result == kIOReturnSuccess else { return }
        isOn = true
        if let m = minutes {
            until = Date().addingTimeInterval(Double(m) * 60)
            timer = Timer.scheduledTimer(withTimeInterval: Double(m) * 60, repeats: false) { [weak self] _ in
                self?.stop()
            }
        } else {
            until = nil
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if isOn { IOPMAssertionRelease(assertionID) }
        isOn = false
        until = nil
    }
}
