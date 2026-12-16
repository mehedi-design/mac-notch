import Foundation

enum Prayer: Int, CaseIterable {
    case fajr, sunrise, dhuhr, asr, maghrib, isha

    var name: String {
        switch self {
        case .fajr: return "Fajr"
        case .sunrise: return "Sunrise"
        case .dhuhr: return "Dhuhr"
        case .asr: return "Asr"
        case .maghrib: return "Maghrib"
        case .isha: return "Isha"
        }
    }

    var isSalah: Bool { self != .sunrise }
}

/// Calculation methods used around the world.
enum CalcMethod: String, CaseIterable, Identifiable {
    case auto, mwl, isna, egypt, makkah, karachi, dubai, kuwait, qatar, singapore, turkey

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automatic (by country)"
        case .mwl: return "Muslim World League"
        case .isna: return "ISNA (North America)"
        case .egypt: return "Egyptian General Authority"
        case .makkah: return "Umm al-Qura, Makkah"
        case .karachi: return "University of Islamic Sciences, Karachi"
        case .dubai: return "Dubai"
        case .kuwait: return "Kuwait"
        case .qatar: return "Qatar"
        case .singapore: return "Singapore / Malaysia / Indonesia"
        case .turkey: return "Diyanet (Turkey)"
        }
    }

    /// Fajr angle, and either an Isha angle or a fixed number of minutes after Maghrib.
    var params: (fajr: Double, isha: Double?, ishaMinutes: Double?) {
        switch self {
        case .auto, .mwl: return (18, 17, nil)
        case .isna: return (15, 15, nil)
        case .egypt: return (19.5, 17.5, nil)
        case .makkah: return (18.5, nil, 90)
        case .karachi: return (18, 18, nil)
        case .dubai: return (18.2, 18.2, nil)
        case .kuwait: return (18, 17.5, nil)
        case .qatar: return (18, nil, 90)
        case .singapore: return (20, 18, nil)
        case .turkey: return (18, 17, nil)
        }
    }

    static func forCountry(_ cc: String?) -> CalcMethod {
        switch (cc ?? "").uppercased() {
        case "US", "CA", "MX": return .isna
        case "SA", "YE", "BH", "OM": return .makkah
        case "EG", "SD", "LY", "SY", "LB", "IQ", "JO", "PS": return .egypt
        case "PK", "BD", "IN", "AF", "NP", "LK": return .karachi
        case "AE": return .dubai
        case "KW": return .kuwait
        case "QA": return .qatar
        case "SG", "MY", "ID", "BN": return .singapore
        case "TR": return .turkey
        default: return .mwl
        }
    }
}

enum AsrMethod: String, CaseIterable, Identifiable {
    case auto, standard, hanafi
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automatic (by country)"
        case .standard: return "Standard (Shafi'i, Maliki, Hanbali)"
        case .hanafi: return "Hanafi"
        }
    }

    static func hanafiCountry(_ cc: String?) -> Bool {
        ["PK", "BD", "IN", "AF"].contains((cc ?? "").uppercased())
    }
}

/// Prayer time calculation (the well-known praytimes.org algorithm),
/// with the "angle-based" rule for high latitudes.
struct PrayerCalculator {
    var lat: Double
    var lon: Double
    var fajrAngle: Double
    var ishaAngle: Double?
    var ishaMinutes: Double?
    var hanafi: Bool

    func times(for date: Date, calendar: Calendar = .current) -> [Prayer: Date] {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let tz = Double(calendar.timeZone.secondsFromGMT(for: date)) / 3600.0
        let jd = julian(c.year ?? 2026, c.month ?? 1, c.day ?? 1) - lon / (15 * 24)

        var fajr = sunAngleTime(jd, fajrAngle, 5.0 / 24, ccw: true)
        let sunrise = sunAngleTime(jd, 0.833, 6.0 / 24, ccw: true)
        let dhuhr = midDay(jd, 12.0 / 24)
        let asr = asrTime(jd, hanafi ? 2 : 1, 13.0 / 24)
        let sunset = sunAngleTime(jd, 0.833, 18.0 / 24, ccw: false)
        var isha: Double
        if let mins = ishaMinutes {
            isha = sunset + mins / 60
        } else {
            isha = sunAngleTime(jd, ishaAngle ?? 17, 18.0 / 24, ccw: false)
        }

        // High latitudes: in summer the sun may never get deep enough below the horizon.
        if !sunrise.isNaN && !sunset.isNaN {
            let night = fixHour(sunrise - sunset)
            fajr = adjustHighLat(fajr, base: sunrise, angle: fajrAngle, night: night, ccw: true)
            if ishaMinutes == nil {
                isha = adjustHighLat(isha, base: sunset, angle: ishaAngle ?? 17, night: night, ccw: false)
            }
        }

        let raw: [Prayer: Double] = [.fajr: fajr, .sunrise: sunrise, .dhuhr: dhuhr,
                                     .asr: asr, .maghrib: sunset, .isha: isha]
        // One minute of precaution, as most prayer timetables do.
        let safety: [Prayer: Double] = [.dhuhr: 1, .asr: 1, .maghrib: 1, .isha: 1]

        let adjust = tz - lon / 15
        let start = calendar.startOfDay(for: date)
        var out: [Prayer: Date] = [:]
        for (p, h) in raw where !h.isNaN {
            let hours = h + adjust + (safety[p] ?? 0) / 60
            let minutes = (hours * 60).rounded()
            out[p] = start.addingTimeInterval(minutes * 60)
        }
        return out
    }

    private func adjustHighLat(_ time: Double, base: Double, angle: Double, night: Double, ccw: Bool) -> Double {
        let portion = angle / 60 * night
        let diff = ccw ? fixHour(base - time) : fixHour(time - base)
        if time.isNaN || diff > portion { return base + (ccw ? -portion : portion) }
        return time
    }

    // MARK: astronomy

    private func julian(_ y0: Int, _ m0: Int, _ d: Int) -> Double {
        var y = Double(y0), m = Double(m0)
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + Double(d) + b - 1524.5
    }

    private func sunPosition(_ jd: Double) -> (decl: Double, eqt: Double) {
        let D = jd - 2451545.0
        let g = fixAngle(357.529 + 0.98560028 * D)
        let q = fixAngle(280.459 + 0.98564736 * D)
        let L = fixAngle(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g))
        let e = 23.439 - 0.00000036 * D
        let RA = darctan2(dcos(e) * dsin(L), dcos(L)) / 15
        let eqt = q / 15 - fixHour(RA)
        let decl = darcsin(dsin(e) * dsin(L))
        return (decl, eqt)
    }

    private func midDay(_ jd: Double, _ t: Double) -> Double {
        fixHour(12 - sunPosition(jd + t).eqt)
    }

    /// Returns NaN when the sun never reaches that angle (polar day/night).
    private func sunAngleTime(_ jd: Double, _ angle: Double, _ t: Double, ccw: Bool) -> Double {
        let decl = sunPosition(jd + t).decl
        let noon = midDay(jd, t)
        let x = (-dsin(angle) - dsin(decl) * dsin(lat)) / (dcos(decl) * dcos(lat))
        let T = darccos(x) / 15
        return noon + (ccw ? -T : T)
    }

    private func asrTime(_ jd: Double, _ factor: Double, _ t: Double) -> Double {
        let decl = sunPosition(jd + t).decl
        let angle = -darccot(factor + dtan(abs(lat - decl)))
        return sunAngleTime(jd, angle, t, ccw: false)
    }

    private func dsin(_ d: Double) -> Double { sin(d * .pi / 180) }
    private func dcos(_ d: Double) -> Double { cos(d * .pi / 180) }
    private func dtan(_ d: Double) -> Double { tan(d * .pi / 180) }
    private func darcsin(_ x: Double) -> Double { asin(x) * 180 / .pi }
    private func darccos(_ x: Double) -> Double { acos(x) * 180 / .pi }
    private func darctan2(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }
    private func darccot(_ x: Double) -> Double { atan(1 / x) * 180 / .pi }
    private func fixAngle(_ a: Double) -> Double { a - 360 * floor(a / 360) }
    private func fixHour(_ a: Double) -> Double { a - 24 * floor(a / 24) }
}

final class PrayerService: ObservableObject {
    @Published var times: [Prayer: Date] = [:]
    @Published var next: Prayer?
    @Published var nextTime: Date?

    let location: LocationService
    var onAlert: ((Prayer) -> Void)?
    private var timer: Timer?
    private var announced: Set<String> = []
    private let d = UserDefaults.standard

    var methodSetting: CalcMethod {
        get { CalcMethod(rawValue: d.string(forKey: "calcMethod") ?? "auto") ?? .auto }
        set { d.set(newValue.rawValue, forKey: "calcMethod"); refresh() }
    }

    var asrSetting: AsrMethod {
        get { AsrMethod(rawValue: d.string(forKey: "asrMethod") ?? "auto") ?? .auto }
        set { d.set(newValue.rawValue, forKey: "asrMethod"); refresh() }
    }

    /// The method actually used (resolves "Automatic").
    var method: CalcMethod {
        methodSetting == .auto ? CalcMethod.forCountry(location.countryCode) : methodSetting
    }

    var hanafi: Bool {
        switch asrSetting {
        case .auto: return AsrMethod.hanafiCountry(location.countryCode)
        case .standard: return false
        case .hanafi: return true
        }
    }

    init(location: LocationService) {
        self.location = location
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.tick()
        }
        // Time zone or clock changed (e.g. travelling): recalculate.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            NSTimeZone.resetSystemTimeZone()
            self?.refresh()
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    private func calculator() -> PrayerCalculator? {
        guard let lat = location.latitude, let lon = location.longitude else { return nil }
        let p = method.params
        return PrayerCalculator(lat: lat, lon: lon, fajrAngle: p.fajr, ishaAngle: p.isha,
                                ishaMinutes: p.ishaMinutes, hanafi: hanafi)
    }

    func refresh() {
        objectWillChange.send()
        guard let calc = calculator() else {
            times = [:]; next = nil; nextTime = nil
            return
        }
        let now = Date()
        let today = calc.times(for: now)
        times = today
        let order: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]
        if let n = order.first(where: { (today[$0] ?? .distantPast) > now }), let t = today[n] {
            next = n
            nextTime = t
        } else if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now),
                  let f = calc.times(for: tomorrow)[.fajr] {
            next = .fajr
            nextTime = f
        } else {
            next = nil
            nextTime = nil
        }
    }

    private func tick() {
        let now = Date()
        let day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
        for p in Prayer.allCases where p.isSalah {
            guard let t = times[p], now >= t, now.timeIntervalSince(t) < 90 else { continue }
            let key = "\(p.rawValue)-\(day)"
            if !announced.contains(key) {
                announced.insert(key)
                onAlert?(p)
            }
        }
        refresh()
    }
}
