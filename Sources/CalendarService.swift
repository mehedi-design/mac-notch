import AppKit

/// Today's and tomorrow's meetings from Google Calendar, with a heads-up
/// in the notch before they start.
@MainActor
final class CalendarService: ObservableObject {
    @Published var items: [AgendaItem] = []
    @Published private(set) var isConnected = false
    @Published private(set) var status: String?   // nil when all is well

    /// (item, isStartingNow) → whether it was shown; if not, it is offered again.
    var onSoon: ((AgendaItem, Bool) -> Bool)?

    private let auth = GoogleAuth()
    private var timers: [Timer] = []
    private var alerted = Set<String>()
    private var cache: [String: [AgendaItem]] = [:]   // calendar ID → last events that loaded
    private var order: [String] = []                  // ticked calendars, in Google's order
    private var declined = Set<String>()              // declined by you, hidden on every calendar
    private var refreshing = false
    private var session = 0                           // bumped on sign in / out, so old replies are ignored

    /// The saved OAuth client, so Settings can prefill it.
    var savedClient: (id: String, secret: String) {
        (auth.credentials?.clientID ?? "", auth.credentials?.clientSecret ?? "")
    }

    /// Minutes before an event to drop the notch (0 = off).
    var leadMinutes: Int { UserDefaults.standard.object(forKey: "calendarLead") as? Int ?? 5 }

    init() {
        timers = [
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
            Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.publish() }
            }
        ]
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        Task {
            // Off the main thread: after an update macOS may ask before handing over the Keychain item.
            await auth.restore()
            guard session == 0 else { return }   // signed in or out meanwhile
            isConnected = auth.isSignedIn
            status = auth.keychainProblem
            refresh()
        }
    }

    func signIn(clientID: String, clientSecret: String) {
        reset()
        status = "Waiting for Google in your browser…"
        let mine = session
        Task {
            do {
                try await auth.signIn(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines),
                                      clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines))
                guard mine == session else { return }
                status = auth.keychainProblem
                isConnected = true
                refresh()
            } catch {
                guard mine == session else { return }
                switch error {
                case GoogleAuthError.denied: status = "Google sign-in was cancelled"
                case GoogleAuthError.timedOut: status = "Sign-in timed out, try again"
                case GoogleAuthError.server(let message): status = message
                default: status = error.localizedDescription
                }
            }
        }
    }

    func signOut() {
        reset()
        isConnected = false
        status = nil
        Task { await auth.signOut() }
    }

    private func reset() {
        session += 1
        refreshing = false
        cache = [:]
        order = []
        declined = []
        items = []
    }

    func refresh() {
        guard isConnected, !refreshing else { return }
        refreshing = true
        let mine = session
        Task {
            await load(mine)
            if mine == session { refreshing = false }
        }
    }

    private struct APIError: Error { let message: String }

    private func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("Bearer \(try await auth.accessToken())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 { return data }
        if code == 401 { auth.expireAccessToken() }   // next try refreshes, or asks to sign in again
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String
        throw APIError(message: code == 403 ? (message ?? "Google refused access") : "Can't reach Google Calendar")
    }

    private func load(_ mine: Int) async {
        struct CalendarList: Decodable { let items: [GoogleCalendarRef] }
        let cal = Calendar.current
        let from = cal.startOfDay(for: Date())
        guard let to = cal.date(byAdding: .day, value: 2, to: from) else { return }
        var problem: String?
        do {
            let url = URL(string: "\(GoogleCalendarAPI.base)/users/me/calendarList?maxResults=250")!
            let list = GoogleCalendarAPI.ticked(try JSONDecoder().decode(CalendarList.self, from: try await get(url)).items)
            var freshDeclined = Set<String>()
            var fresh: [String: [AgendaItem]] = [:]
            for c in list {
                do {
                    let data = try await get(GoogleCalendarAPI.eventsURL(calendarID: c.id, from: from, to: to))
                    fresh[c.id] = try GoogleCalendarAPI.parseEvents(data, color: c.backgroundColor.flatMap(Self.color),
                                                                    now: Date())
                    if c.primary == true { freshDeclined = try GoogleCalendarAPI.declinedIDs(data) }
                } catch GoogleAuthError.signInAgain {
                    throw GoogleAuthError.signInAgain
                } catch {
                    fresh[c.id] = cache[c.id]   // keep what we had
                    if c.primary == true { freshDeclined = declined }
                    problem = (error as? APIError)?.message ?? "Can't reach Google Calendar"
                }
            }
            guard mine == session else { return }
            order = list.map(\.id)
            cache = fresh
            declined = freshDeclined
        } catch GoogleAuthError.signInAgain {
            guard mine == session else { return }
            reset()
            isConnected = false
            status = "Sign in again"
            return
        } catch {
            problem = (error as? APIError)?.message ?? "Can't reach Google Calendar"
        }
        guard mine == session else { return }
        status = problem ?? auth.keychainProblem
        publish()
    }

    private func publish() {
        let now = Date()
        let lists = order.map { (cache[$0] ?? []).filter { ($0.end ?? $0.start ?? now) > now } }
        let top = GoogleCalendarAPI.merge(lists, hiding: declined)
        if top != items { items = top }
        checkAlerts()
    }

    private func checkAlerts() {
        let now = Date()
        let lead = Double(leadMinutes) * 60
        for item in items {
            guard let start = item.start, !item.allDay else { continue }
            let until = start.timeIntervalSince(now)
            if lead > 0, until > 0, until <= lead, !alerted.contains(item.id + "-soon") {
                if onSoon?(item, false) == true { alerted.insert(item.id + "-soon") }
            }
            // 5 minutes, so it survives a short open panel or waking from sleep.
            if until <= 0, until > -300, !alerted.contains(item.id + "-now") {
                if onSoon?(item, true) == true { alerted.insert(item.id + "-now") }
            }
        }
    }

    private static func color(_ hex: String) -> NSColor? {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                       blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
