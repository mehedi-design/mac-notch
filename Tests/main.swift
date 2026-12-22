import Foundation

func check(_ ok: Bool, _ name: String) { if !ok { print("FAIL: \(name)"); exit(1) } }
let now = ISO8601DateFormatter().date(from: "2026-12-22T08:00:00Z")!

func ev(_ id: String, _ extra: String, start: String = "2026-12-22T09:00:00Z", end: String = "2026-12-22T10:00:00Z") -> String {
    #"{"id":"\#(id)","iCalUID":"\#(id)","start":{"dateTime":"\#(start)"},"end":{"dateTime":"\#(end)"}\#(extra)}"#
}
func parse(_ events: [String]) -> [AgendaItem] {
    try! GoogleCalendarAPI.parseEvents(Data("{\"items\":[\(events.joined(separator: ","))]}".utf8), color: nil, now: now)
}

check(parse([ev("a", #","status":"cancelled""#)]).isEmpty, "cancelled dropped")
check(parse([ev("b", #","attendees":[{"self":true,"responseStatus":"declined"}]"#)]).isEmpty, "declined dropped")
check(parse([ev("c", #","eventType":"workingLocation""#)]).isEmpty, "working location dropped")
check(parse([ev("d", "", start: "2026-12-22T06:00:00Z", end: "2026-12-22T07:00:00Z")]).isEmpty, "ended dropped")
check(parse([ev("e", "")]).first?.title == "Untitled event", "untitled")
check(parse([ev("f", #","hangoutLink":"https://meet.google.com/abc""#)]).first?.joinURL?.host == "meet.google.com", "meet link")
check(parse([ev("g", #","description":"<a href=\"https://us02web.zoom.us/j/1?pwd=x&amp;a=2\">Zoom</a>""#)])
    .first?.joinURL?.absoluteString == "https://us02web.zoom.us/j/1?pwd=x&a=2", "zoom in html")
check(parse([ev("h", #","location":"https://evil.example/zoom.us""#)]).first?.joinURL == nil, "unknown host")

let day = try! GoogleCalendarAPI.parseEvents(Data(#"{"items":[{"id":"i","start":{"date":"2026-12-22"},"end":{"date":"2026-12-23"}}]}"#.utf8), color: nil, now: now)
check(day.first?.allDay == true && day.first?.start == Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22)), "all day is local")

check(GoogleCalendarAPI.merge([parse([ev("j", "")]), parse([ev("j", "")])]).count == 1, "duplicate across calendars")
check(GoogleCalendarAPI.eventsURL(calendarID: "en.bd#holiday@group.v.calendar.google.com", from: now, to: now)
    .absoluteString.contains("en.bd%23holiday"), "calendar id encoded")
print("OK")
