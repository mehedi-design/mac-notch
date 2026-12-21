import AppKit
import EventKit

struct AgendaItem: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date?
    let end: Date?
    let allDay: Bool
    let isReminder: Bool
    let color: NSColor?
    let location: String?
    let joinURL: URL?
}

/// Upcoming calendar events (meetings, birthdays, anything) and reminders
/// for today and tomorrow, with a heads-up in the notch before they start.
final class CalendarService: ObservableObject {
    @Published var items: [AgendaItem] = []
    @Published var eventsAccess = false
    @Published var remindersAccess = false
    @Published var denied = false

    var onSoon: ((AgendaItem, Bool) -> Void)?   // (item, isStartingNow)

    private let store = EKEventStore()
    private var timer: Timer?
    private var alerted = Set<String>()
    private var reminderItems: [AgendaItem] = []
    private var eventItems: [AgendaItem] = []

    var hasAccess: Bool { eventsAccess || remindersAccess }

    /// Minutes before an event to drop the notch (0 = off).
    var leadMinutes: Int { UserDefaults.standard.object(forKey: "calendarLead") as? Int ?? 5 }

    init() {
        updateStatus()
        if hasAccess { refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self, self.hasAccess else { return }
            self.refresh()
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    private func updateStatus() {
        let e = EKEventStore.authorizationStatus(for: .event)
        let r = EKEventStore.authorizationStatus(for: .reminder)
        eventsAccess = (e == .fullAccess)
        remindersAccess = (r == .fullAccess)
        denied = (e == .denied || e == .restricted) && (r == .denied || r == .restricted)
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            guard let self else { return }
            self.store.requestFullAccessToReminders { _, _ in
                DispatchQueue.main.async {
                    self.updateStatus()
                    self.refresh()
                }
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func refresh() {
        updateStatus()
        let cal = Calendar.current
        let now = Date()
        guard let endOfTomorrow = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) else { return }

        if eventsAccess {
            let pred = store.predicateForEvents(withStart: cal.startOfDay(for: now), end: endOfTomorrow, calendars: nil)
            eventItems = store.events(matching: pred)
                .filter { ($0.endDate ?? now) > now && $0.status != .canceled }
                .map { ev in
                    AgendaItem(id: "e-" + (ev.calendarItemIdentifier) + "-\(ev.startDate.timeIntervalSince1970)",
                               title: ev.title ?? "Untitled event",
                               start: ev.startDate, end: ev.endDate, allDay: ev.isAllDay,
                               isReminder: false, color: ev.calendar?.color,
                               location: ev.location?.isEmpty == false ? ev.location : nil,
                               joinURL: Self.findJoinURL(ev))
                }
        } else {
            eventItems = []
        }

        if remindersAccess {
            let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: endOfTomorrow, calendars: nil)
            store.fetchReminders(matching: pred) { [weak self] rems in
                let mapped: [AgendaItem] = (rems ?? []).prefix(30).map { r in
                    let comps = r.dueDateComponents
                    let due = comps.flatMap { cal.date(from: $0) }
                    let hasTime = comps?.hour != nil
                    return AgendaItem(id: "r-" + r.calendarItemIdentifier, title: r.title ?? "Reminder",
                                      start: due, end: nil, allDay: !hasTime, isReminder: true,
                                      color: r.calendar?.color, location: nil, joinURL: nil)
                }
                DispatchQueue.main.async {
                    self?.reminderItems = mapped
                    self?.merge()
                }
            }
        } else {
            reminderItems = []
        }
        merge()
    }

    private func merge() {
        let all = (eventItems + reminderItems).sorted { a, b in
            let da = a.start ?? .distantFuture, db = b.start ?? .distantFuture
            if Calendar.current.isDate(da, inSameDayAs: db), a.allDay != b.allDay { return a.allDay }
            return da < db
        }
        let top = Array(all.prefix(25))
        if top != items { items = top }
        checkAlerts()
    }

    private func checkAlerts() {
        let now = Date()
        let lead = Double(leadMinutes) * 60
        for item in items {
            guard let start = item.start, !item.allDay else { continue }
            let until = start.timeIntervalSince(now)
            if !item.isReminder, lead > 0, until > 0, until <= lead, !alerted.contains(item.id + "-soon") {
                alerted.insert(item.id + "-soon")
                onSoon?(item, false)
            }
            if until <= 0, until > -90, !alerted.contains(item.id + "-now") {
                alerted.insert(item.id + "-now")
                onSoon?(item, true)
            }
        }
    }

    /// Finds a Zoom / Meet / Teams / Webex… link in the event.
    static func findJoinURL(_ ev: EKEvent) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
                     "webex.com", "whereby.com", "meet.jit.si", "gotomeeting.com", "facetime.apple.com"]
        func match(_ u: URL) -> Bool {
            guard let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  let host = u.host?.lowercased() else { return false }
            return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        if let u = ev.url, match(u) { return u }
        let text = [ev.location, ev.notes].compactMap { $0 }.joined(separator: "\n")
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let u = m.url, match(u) { return u }
        }
        return nil
    }
}
