import Foundation
import IOKit.ps

final class BatteryMonitor: ObservableObject {
    enum Event {
        case plugged(Int)
        case unplugged(Int)
        case low(Int)
        case full
    }

    @Published var percent: Int = 100
    @Published var charging = false
    @Published var onAC = false
    @Published var hasBattery = true

    var onEvent: ((Event) -> Void)?

    private var source: CFRunLoopSource?
    private var warned20 = false
    private var warned10 = false
    private var notifiedFull = false
    private var started = false
    private var timer: Timer?

    init() {
        read()
        started = true
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let unmanaged = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { monitor.read() }
        }, ctx) {
            let src = unmanaged.takeRetainedValue()
            source = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
        // Fallback poll, in case a notification is missed.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.read() }
    }

    func read() {
        guard let infoU = IOPSCopyPowerSourcesInfo() else { hasBattery = false; return }
        let blob = infoU.takeRetainedValue()
        guard let listU = IOPSCopyPowerSourcesList(blob) else { hasBattery = false; return }
        let list = listU.takeRetainedValue() as NSArray

        var found = false
        for item in list {
            let ps = item as AnyObject
            guard let descU = IOPSGetPowerSourceDescription(blob, ps) else { continue }
            guard let d = descU.takeUnretainedValue() as NSDictionary as? [String: Any] else { continue }
            guard (d["Type"] as? String) == "InternalBattery" else { continue }
            found = true

            let cur = d["Current Capacity"] as? Int ?? 0
            let mx = d["Max Capacity"] as? Int ?? 100
            let pct = mx > 0 ? Int((Double(cur) / Double(mx) * 100).rounded()) : cur
            let isCharging = d["Is Charging"] as? Bool ?? false
            let ac = (d["Power Source State"] as? String) == "AC Power"

            if started {
                if ac && !onAC { onEvent?(.plugged(pct)) }
                if !ac && onAC { onEvent?(.unplugged(pct)) }
            }

            if !ac {
                if pct <= 10 && !warned10 {
                    warned10 = true; warned20 = true
                    onEvent?(.low(pct))
                } else if pct <= 20 && !warned20 {
                    warned20 = true
                    onEvent?(.low(pct))
                }
            } else {
                warned10 = false
                warned20 = false
            }

            if ac && pct >= 100 && !notifiedFull && started {
                notifiedFull = true
                onEvent?(.full)
            }
            if pct < 95 { notifiedFull = false }

            percent = pct
            charging = isCharging
            onAC = ac
        }
        hasBattery = found
    }
}
