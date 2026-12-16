import Foundation
import CoreLocation
import AppKit

/// Finds where the Mac is (Location Services), or uses a city the user typed.
/// The last known place is saved, so prayer times work offline and on launch.
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var latitude: Double?
    @Published var longitude: Double?
    @Published var placeName: String = ""
    @Published var countryCode: String?
    @Published var denied = false
    @Published var message = ""

    var onChange: (() -> Void)?

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var timer: Timer?
    private let d = UserDefaults.standard

    var useAuto: Bool {
        get { d.object(forKey: "autoLocation") as? Bool ?? true }
        set {
            d.set(newValue, forKey: "autoLocation")
            objectWillChange.send()
            if newValue { start() }
        }
    }

    var hasLocation: Bool { latitude != nil && longitude != nil }

    override init() {
        super.init()
        if let lat = d.object(forKey: "lat") as? Double, let lon = d.object(forKey: "lon") as? Double {
            latitude = lat
            longitude = lon
        }
        placeName = d.string(forKey: "placeName") ?? ""
        countryCode = d.string(forKey: "countryCode")

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        if useAuto { start() }

        // Re-check every 3 hours and after wake, so travelling users get the right times.
        timer = Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { [weak self] _ in
            if self?.useAuto == true { self?.start() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            if self?.useAuto == true { self?.start() }
        }
    }

    func start() {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            denied = true
            return
        }
        denied = false
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestLocation()
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        DispatchQueue.main.async {
            self.denied = (s == .denied || s == .restricted)
            if self.useAuto && s != .notDetermined && !self.denied { m.requestLocation() }
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        DispatchQueue.main.async { self.handle(loc) }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async {
            if !self.hasLocation { self.message = "Couldn't get your location. You can type a city in Settings." }
        }
    }

    private func handle(_ loc: CLLocation) {
        // Skip tiny moves: prayer times only change with real travel.
        if let lat = latitude, let lon = longitude, !placeName.isEmpty {
            let old = CLLocation(latitude: lat, longitude: lon)
            if old.distance(from: loc) < 3000 { return }
        }
        geocoder.reverseGeocodeLocation(loc) { [weak self] marks, _ in
            let mark = marks?.first
            let name = [mark?.locality ?? mark?.subAdministrativeArea ?? mark?.administrativeArea, mark?.country]
                .compactMap { $0 }.joined(separator: ", ")
            DispatchQueue.main.async {
                self?.apply(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                            name: name.isEmpty ? "Current location" : name, country: mark?.isoCountryCode)
            }
        }
    }

    /// Manual city search, e.g. "London" or "Bogura, Bangladesh".
    func setCity(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        message = "Searching…"
        geocoder.geocodeAddressString(q) { [weak self] marks, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let mark = marks?.first, let loc = mark.location else {
                    self.message = "City not found. Try \"City, Country\"."
                    return
                }
                self.useAuto = false
                let name = [mark.locality ?? mark.name, mark.country].compactMap { $0 }.joined(separator: ", ")
                self.apply(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                           name: name, country: mark.isoCountryCode)
                self.message = ""
            }
        }
    }

    private func apply(lat: Double, lon: Double, name: String, country: String?) {
        latitude = lat
        longitude = lon
        placeName = name
        countryCode = country
        message = ""
        d.set(lat, forKey: "lat")
        d.set(lon, forKey: "lon")
        d.set(name, forKey: "placeName")
        d.set(country, forKey: "countryCode")
        onChange?()
    }
}
