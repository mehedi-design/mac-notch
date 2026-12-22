import AppKit

struct AgendaItem: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date?
    let end: Date?
    let allDay: Bool
    var isReminder: Bool = false
    let color: NSColor?
    let location: String?
    let joinURL: URL?
}

struct GoogleCalendarRef: Decodable {
    let id: String
    let selected: Bool?
    let backgroundColor: String?
}

/// Request URLs and response parsing for Google Calendar. No networking here,
/// so `scripts/test.sh` can check it on its own.
enum GoogleCalendarAPI {
    static let base = "https://www.googleapis.com/calendar/v3"

    private struct Events: Decodable { let items: [Event]? }
    private struct Event: Decodable {
        struct Time: Decodable { let dateTime: String?; let date: String? }
        struct Attendee: Decodable { let `self`: Bool?; let responseStatus: String? }
        struct Conference: Decodable {
            struct EntryPoint: Decodable { let entryPointType: String?; let uri: String? }
            let entryPoints: [EntryPoint]?
        }
        let id: String
        let iCalUID, status, summary, location, description, hangoutLink, eventType: String?
        let start, end: Time?
        let attendees: [Attendee]?
        let conferenceData: Conference?
    }

    static func eventsURL(calendarID: String, from: Date, to: Date) -> URL {
        // IDs contain "#" and "@", so encode the whole ID as one path segment.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let id = calendarID.addingPercentEncoding(withAllowedCharacters: allowed) ?? calendarID
        let iso = ISO8601DateFormatter()
        var c = URLComponents(string: "\(base)/calendars/\(id)/events")!
        c.queryItems = [URLQueryItem(name: "singleEvents", value: "true"),
                        URLQueryItem(name: "orderBy", value: "startTime"),
                        URLQueryItem(name: "maxResults", value: "50"),
                        URLQueryItem(name: "timeMin", value: iso.string(from: from)),
                        URLQueryItem(name: "timeMax", value: iso.string(from: to))]
        return c.url!
    }

    static func parseEvents(_ data: Data, color: NSColor?, now: Date) throws -> [AgendaItem] {
        let iso = ISO8601DateFormatter()
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.dateFormat = "yyyy-MM-dd"   // local time zone: an all-day event starts at local midnight
        func date(_ t: Event.Time?) -> Date? {
            if let s = t?.dateTime { return iso.date(from: s) }
            return t?.date.flatMap { day.date(from: $0) }
        }

        return try JSONDecoder().decode(Events.self, from: data).items?.compactMap { e -> AgendaItem? in
            guard e.status != "cancelled", e.eventType != "workingLocation",
                  e.attendees?.contains(where: { $0.`self` == true && $0.responseStatus == "declined" }) != true,
                  let start = date(e.start) else { return nil }
            let end = date(e.end)
            guard (end ?? start) > now else { return nil }
            let video = e.conferenceData?.entryPoints?.filter { $0.entryPointType == "video" }.compactMap(\.uri) ?? []
            let text = [e.location, e.description].compactMap { $0 }.joined(separator: "\n")
                .replacingOccurrences(of: "&amp;", with: "&")
            return AgendaItem(id: "\(e.iCalUID ?? e.id)-\(start.timeIntervalSince1970)",
                              title: e.summary ?? "Untitled event",
                              start: start, end: end, allDay: e.start?.dateTime == nil, color: color,
                              location: e.location?.isEmpty == false ? e.location : nil,
                              joinURL: joinURL(links: [e.hangoutLink].compactMap { $0 } + video, text: text))
        } ?? []
    }

    /// One list, each meeting once: by day, all-day first, then by start time.
    static func merge(_ lists: [[AgendaItem]]) -> [AgendaItem] {
        var seen = Set<String>()
        let all = lists.flatMap { $0 }.filter { seen.insert($0.id).inserted }.sorted { a, b in
            let da = a.start ?? .distantFuture, db = b.start ?? .distantFuture
            if Calendar.current.isDate(da, inSameDayAs: db), a.allDay != b.allDay { return a.allDay }
            return da < db
        }
        return Array(all.prefix(25))
    }

    /// Finds a Zoom / Meet / Teams / Webex… link.
    static func joinURL(links: [String], text: String) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
                     "webex.com", "whereby.com", "meet.jit.si", "gotomeeting.com", "facetime.apple.com"]
        func match(_ u: URL) -> Bool {
            guard let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  let host = u.host?.lowercased() else { return false }
            return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        if let u = links.compactMap({ URL(string: $0) }).first(where: match) { return u }
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first(where: match)
    }
}
