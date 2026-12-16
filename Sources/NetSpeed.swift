import Foundation
import Darwin

/// Live internet speed, from the byte counters of the Mac's network interfaces.
final class NetSpeedMonitor: ObservableObject {
    @Published var down: Double = 0   // bytes per second
    @Published var up: Double = 0

    private var lastIn: [String: UInt32] = [:]
    private var lastOut: [String: UInt32] = [:]
    private var lastTime = Date()
    private var timer: Timer?

    init() {
        _ = sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }

    private func update() {
        let now = Date()
        let dt = max(0.2, now.timeIntervalSince(lastTime))
        lastTime = now
        let (inBytes, outBytes) = sample()
        down = Double(inBytes) / dt
        up = Double(outBytes) / dt
    }

    /// Bytes received / sent since the last sample, over all real interfaces.
    private func sample() -> (UInt64, UInt64) {
        var ptr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ptr) == 0, let first = ptr else { return (0, 0) }
        defer { freeifaddrs(ptr) }

        var totalIn: UInt64 = 0, totalOut: UInt64 = 0
        var seenIn: [String: UInt32] = [:], seenOut: [String: UInt32] = [:]
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cur {
            defer { cur = p.pointee.ifa_next }
            guard let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let raw = p.pointee.ifa_data else { continue }
            let name = String(cString: p.pointee.ifa_name)
            // Real traffic only: Wi-Fi/Ethernet (en*), cellular (pdp_ip*); skip loopback,
            // VPN tunnels (counted twice otherwise), bridges and virtual adapters.
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            guard (p.pointee.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            let data = raw.assumingMemoryBound(to: if_data.self).pointee
            let i = data.ifi_ibytes, o = data.ifi_obytes
            if let li = lastIn[name] { totalIn += UInt64(i &- li) }   // &- handles 32-bit wrap
            if let lo = lastOut[name] { totalOut += UInt64(o &- lo) }
            seenIn[name] = i
            seenOut[name] = o
        }
        lastIn = seenIn
        lastOut = seenOut
        return (totalIn, totalOut)
    }

    /// "1.2 MB/s", "340 KB/s"
    static func format(_ bps: Double, short: Bool = false) -> String {
        let kb = bps / 1024
        if kb < 1 { return short ? "0K" : "0 KB/s" }
        if kb < 1000 { return short ? "\(Int(kb))K" : "\(Int(kb)) KB/s" }
        let mb = kb / 1024
        if short { return mb < 10 ? String(format: "%.1fM", mb) : "\(Int(mb))M" }
        return String(format: mb < 10 ? "%.1f MB/s" : "%.0f MB/s", mb)
    }
}
