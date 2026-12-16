import Foundation

enum Fmt {
    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short   // follows the user's 12h / 24h setting
        return f
    }()

    static func time(_ d: Date) -> String { timeFmt.string(from: d) }

    /// "1h 20m", "42m", "<1m"
    static func countdown(_ seconds: TimeInterval) -> String {
        let t = max(0, Int(seconds))
        let h = t / 3600, m = (t % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "<1m"
    }

    /// Very short form for the closed notch: "1h" or "42m".
    static func short(_ seconds: TimeInterval) -> String {
        let t = max(0, Int(seconds))
        let h = t / 3600, m = (t % 3600) / 60
        return h > 0 ? "\(h)h" : "\(m)m"
    }

    static func gb(_ bytes: Double) -> String {
        String(format: "%.1f", bytes / 1_073_741_824)
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func longDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: d)
    }

    static func hijriDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "d MMMM y"
        return f.string(from: d) + " AH"
    }
}
