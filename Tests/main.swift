import Security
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
// expected value from: openssl dgst -sha256 -binary | base64, URL-safe, unpadded
check(GoogleAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUIU1r1wWy2I2aZeLd1ynY") == "P349ZZbrdxGHo7lC2KgS_nKivZM-IdW0XXOBuvS4Ekw", "pkce") 
let q = GoogleAuth.authURL(clientID: "id", redirect: "http://127.0.0.1:5000", state: "s", challenge: "c").absoluteString
check(q.contains("calendar.readonly") && q.contains("access_type=offline") && q.contains("code_challenge_method=S256"), "auth url")
if case .success(let c)? = GoogleAuth.code(fromRequestLine: "GET /?state=s&code=4%2Fab HTTP/1.1", state: "s") { check(c == "4/ab", "code") } else { check(false, "code") }
if case .success? = GoogleAuth.code(fromRequestLine: "GET /?state=bad&code=x HTTP/1.1", state: "s") { check(false, "state mismatch") }
if case .failure(.denied)? = GoogleAuth.code(fromRequestLine: "GET /?state=s&error=access_denied HTTP/1.1", state: "s") {} else { check(false, "denied") }
check(GoogleAuth.code(fromRequestLine: "GET /favicon.ico HTTP/1.1", state: "s") == nil, "unrelated")
if case .signInAgain = GoogleAuth.tokenError(status: 400, body: Data(#"{"error":"invalid_grant"}"#.utf8)) {} else { check(false, "invalid_grant") }
if case .server = GoogleAuth.tokenError(status: 503, body: Data()) {} else { check(false, "server error") }

let vm = NotchViewModel()
let join = PeekMessage(icon: "video.fill", text: "Standup", color: .green, joinURL: URL(string: "https://meet.google.com/a"))
vm.state = .open
check(!vm.showPeek(join), "not delivered while panel is open")
vm.state = .closed
check(vm.showPeek(join), "delivered when closed")
check(!vm.showPeek(PeekMessage(icon: "speaker", text: "Volume", color: .white, level: 0.5)), "volume does not replace join banner")
check(!vm.showPeek(join, keepIfBlocked: false), "next meeting waits for this banner")
check(vm.peek == join, "join banner still up")
vm.dismissPeek()
check(vm.state == .closed && vm.peek == nil, "dismissed")

// Review I1: your own copy wins, and a meeting you declined stays hidden even if a colleague's calendar has it.
let refs = GoogleCalendarAPI.ticked([GoogleCalendarRef(id: "colleague", selected: true, backgroundColor: nil, primary: nil),
                                     GoogleCalendarRef(id: "hidden", selected: nil, backgroundColor: nil, primary: nil),
                                     GoogleCalendarRef(id: "me", selected: true, backgroundColor: nil, primary: true)])
check(refs.map(\.id) == ["me", "colleague"], "primary calendar first")
let mine = Data("{\"items\":[\(ev("k", #","attendees":[{"self":true,"responseStatus":"declined"}]"#))]}".utf8)
let declined = try! GoogleCalendarAPI.declinedIDs(mine)
check(GoogleCalendarAPI.merge([parse([ev("k", "")])], hiding: declined).isEmpty, "declined hidden on every calendar")

// Review I2: a refused Keychain read is not the same as "never signed in".
check(GoogleAuth.keychainMessage(errSecSuccess) == nil && GoogleAuth.keychainMessage(errSecItemNotFound) == nil, "keychain fine")
check(GoogleAuth.keychainMessage(errSecUserCanceled) != nil, "keychain refused")

// Review I3: peeks blocked by a Join banner show afterwards instead of vanishing.
let held = NotchViewModel()
held.showPeek(join)
held.showPeek(PeekMessage(icon: "speaker", text: "Volume", color: .white, level: 0.5))
held.showPeek(PeekMessage(icon: "battery.25", text: "Battery low", color: .red))
held.showPeek(PeekMessage(icon: "calendar", text: "Retried by calendar", color: .cyan), keepIfBlocked: false)
held.showPeek(PeekMessage(icon: "moon", text: "Prayer", color: .mint))
held.dismissPeek()
check(held.peek?.text == "Battery low", "held peek shown after banner")
held.dismissPeek()
check(held.peek?.text == "Prayer", "next held peek, volume and calendar not held")
held.dismissPeek()
check(held.peek == nil && held.state == .closed, "nothing left")
// Home tab headline: skips what is running and all-day entries.
let running = ev("r", "", start: "2026-12-22T07:30:00Z", end: "2026-12-22T08:30:00Z")
let later = ev("l", "", start: "2026-12-22T09:34:00Z", end: "2026-12-22T10:00:00Z")
check(GoogleCalendarAPI.headline(day + parse([running, later]), now: now) == "Your next meeting is in 1h 34m", "next meeting countdown")
check(GoogleCalendarAPI.headline(day, now: now) == "No more meetings today or tomorrow", "nothing left")
print("OK")
