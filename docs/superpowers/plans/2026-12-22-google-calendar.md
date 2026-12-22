# Google Calendar Meeting Reminders Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace EventKit with a Google account in NotchAll, with a Join button on meeting reminders.

**Architecture:** `GoogleAuth` does OAuth (loopback + PKCE) and Keychain storage. `GoogleCalendarAPI` is pure request/response logic. `CalendarService` keeps its name and `items` / `onSoon` surface, now fed by Google.

**Tech Stack:** Swift, SwiftUI, Foundation, Network, CryptoKit, Security. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-22-google-calendar-design.md`

## Global Constraints
- Build is plain `swiftc` over `Sources/*.swift` (`scripts/build.sh`), macOS 14+, arm64 + x86_64.
- Scope exactly `https://www.googleapis.com/auth/calendar.readonly`.
- No secrets in the repo; client ID, client secret and refresh token live only in the Keychain.
- One account. Today and tomorrow. Refresh every 60 s and on wake.
- Join banners stay 30 s; hovering them does not open the panel.
- EventKit, its Info.plist strings and Apple Reminders are removed.

## Review Focus
1. Another peek (volume, notification, battery) arrives while the Join banner is up: the banner stays. (Task 4, manual)
2. Panel is open when a reminder is due: the reminder shows after it closes, not lost. (Task 4, manual)
3. Refresh token revoked or expired: "Sign in again", not a silent empty list. (Task 2 test)
4. Offline or one calendar fails: last loaded meetings stay. (Task 3, manual)
5. Same meeting on two ticked calendars: listed and alerted once. (Task 1 test)

---

### Task 1: Calendar parsing and test runner

**Files:**
- Create: `Sources/GoogleCalendarAPI.swift`, `Tests/main.swift`, `scripts/test.sh`
- Modify: `Sources/CalendarService.swift` (move `AgendaItem` out; move the host list of `findJoinURL`)

**Interfaces — Produces:**
- `struct AgendaItem` (unchanged fields; `var isReminder: Bool = false` until Task 3). `color: NSColor?`.
- `struct GoogleCalendarRef: Decodable { id: String; selected: Bool?; backgroundColor: String? }`
- `enum GoogleCalendarAPI`:
  - `eventsURL(calendarID: String, from: Date, to: Date) -> URL` (`singleEvents=true`, `orderBy=startTime`, `maxResults=50`; ID percent-encoded as one path segment)
  - `parseEvents(_ data: Data, color: NSColor?, now: Date) throws -> [AgendaItem]`
  - `merge(_ lists: [[AgendaItem]]) -> [AgendaItem]` (dedupe by `id`; per day all-day first, then by start; max 25)
  - `joinURL(links: [String], text: String) -> URL?`

Parsing rules: drop `status == "cancelled"`, events where the `self` attendee has `responseStatus == "declined"`, `eventType == "workingLocation"`, and events already ended. `id` = `iCalUID` (fallback `id`) + start epoch. `date`-only values are local midnight and `allDay`. Missing `summary` is "Untitled event". Join link order: `hangoutLink`, `conferenceData` video entry points, then links found in `location` and `description` (turn `&amp;` into `&`). Only the hosts already listed in `findJoinURL`, http/https only.

- [ ] **Step 1: Write `scripts/test.sh` and the failing tests**

```bash
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Sources/GoogleCalendarAPI.swift Tests/main.swift -o build/tests
./build/tests
```

```swift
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
```

- [ ] **Step 2:** `chmod +x scripts/test.sh && ./scripts/test.sh` — expect compile failure (`GoogleCalendarAPI` missing).
- [ ] **Step 3:** Implement `Sources/GoogleCalendarAPI.swift`; make `CalendarService.findJoinURL` call `GoogleCalendarAPI.joinURL`.
- [ ] **Step 4:** `./scripts/test.sh` prints `OK`; `./scripts/build.sh` succeeds.
- [ ] **Step 5:** `git add Sources Tests scripts/test.sh && git commit -m "Add Google Calendar event parsing and tests"`

### Task 2: Google sign-in

**Files:**
- Create: `Sources/GoogleAuth.swift`
- Modify: `Tests/main.swift` (add above `print("OK")`), `scripts/test.sh` (add the source)

**Interfaces — Produces:**
- `struct GoogleCredentials: Codable { clientID: String; clientSecret: String; refreshToken: String? }`
- `enum GoogleAuthError: Error { case signInAgain, denied, timedOut, server(String) }`
- `final class GoogleAuth` (`@MainActor`): `var credentials: GoogleCredentials?` (Keychain service `com.nirobislam.notchall.google`), `var isSignedIn: Bool`, `signIn(clientID: String, clientSecret: String) async throws`, `accessToken() async throws -> String` (cached until 60 s before expiry), `signOut() async` (revoke, then forget the refresh token)
- `nonisolated static func challenge(for verifier: String) -> String`
- `nonisolated static func authURL(clientID: String, redirect: String, state: String, challenge: String) -> URL`
- `nonisolated static func code(fromRequestLine: String, state: String) -> Result<String, GoogleAuthError>?` (`nil` = unrelated request, keep listening)
- `nonisolated static func tokenError(status: Int, body: Data) -> GoogleAuthError`

Sign-in: `NWListener` bound to `127.0.0.1` on any port; open `https://accounts.google.com/o/oauth2/v2/auth` in the default browser with `access_type=offline`, `prompt=consent`, S256 PKCE and a random `state`; answer the callback with a plain "You can close this tab" page; exchange at `https://oauth2.googleapis.com/token`; revoke at `https://oauth2.googleapis.com/revoke`. 5 minute timeout; a second attempt cancels the first listener. `invalid_grant` drops the stored refresh token.

- [ ] **Step 1: Failing tests**

```swift
// RFC 7636 appendix B
check(GoogleAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUIU1r1wWy2I2aZeLd1ynY") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "pkce") 
let q = GoogleAuth.authURL(clientID: "id", redirect: "http://127.0.0.1:5000", state: "s", challenge: "c").absoluteString
check(q.contains("calendar.readonly") && q.contains("access_type=offline") && q.contains("code_challenge_method=S256"), "auth url")
if case .success(let c)? = GoogleAuth.code(fromRequestLine: "GET /?state=s&code=4%2Fab HTTP/1.1", state: "s") { check(c == "4/ab", "code") } else { check(false, "code") }
if case .success? = GoogleAuth.code(fromRequestLine: "GET /?state=bad&code=x HTTP/1.1", state: "s") { check(false, "state mismatch") }
if case .failure(.denied)? = GoogleAuth.code(fromRequestLine: "GET /?state=s&error=access_denied HTTP/1.1", state: "s") {} else { check(false, "denied") }
check(GoogleAuth.code(fromRequestLine: "GET /favicon.ico HTTP/1.1", state: "s") == nil, "unrelated")
if case .signInAgain = GoogleAuth.tokenError(status: 400, body: Data(#"{"error":"invalid_grant"}"#.utf8)) {} else { check(false, "invalid_grant") }
if case .server = GoogleAuth.tokenError(status: 503, body: Data()) {} else { check(false, "server error") }
```

- [ ] **Step 2:** `./scripts/test.sh` — expect compile failure.
- [ ] **Step 3:** Implement `Sources/GoogleAuth.swift` to the interfaces above.
- [ ] **Step 4:** `./scripts/test.sh` prints `OK`; `./scripts/build.sh` succeeds.
- [ ] **Step 5:** `git commit -am "Add Google OAuth sign-in"` (plus `git add Sources/GoogleAuth.swift` first).

### Task 3: Switch the app to Google, remove EventKit

**Files:**
- Modify: `Sources/CalendarService.swift` (rewrite), `Sources/SettingsView.swift:28-35,106-123`, `Sources/NewTabs.swift` (`CalendarTab`, `AgendaRow`), `Sources/AppDelegate.swift:182-195`, `Sources/GoogleCalendarAPI.swift` (drop `isReminder`), `Resources/Info.plist` (remove the four Calendars/Reminders keys)

**Interfaces — Consumes:** Tasks 1 and 2. **Produces:** `CalendarService` with `items`, `onSoon`, `leadMinutes`, `@Published var isConnected: Bool`, `@Published var status: String?` (nil when fine), `signIn(clientID:clientSecret:)`, `signOut()`, `refresh()`.

- [ ] **Step 1:** Rewrite `CalendarService`: fetch `calendarList`, then events for calendars with `selected == true`, `GoogleCalendarAPI.merge`. Refresh every 60 s and on `NSWorkspace.didWakeNotification`; alert check every 15 s against cached items. No overlapping refreshes. On network or per-calendar failure keep that calendar's last items; on `.signInAgain` clear items and set status "Sign in again"; on an API 403 show Google's message (API not enabled).
- [ ] **Step 2:** Settings section "Google Calendar": signed out shows Client ID `TextField`, client secret `SecureField`, "Sign in with Google", `status`; signed in shows the lead-time picker and "Sign out".
- [ ] **Step 3:** `CalendarTab` signed out: one line plus "Set up in Settings" (`vm.openSettings?()`); show `status` above the list. Remove reminder branches from the tab, `AgendaRow` and `AppDelegate`.
- [ ] **Step 4:** `./scripts/test.sh && ./scripts/build.sh` succeed; `grep -rn "EventKit\|EKEvent\|isReminder\|NSCalendars\|NSReminders" Sources Resources` prints nothing.
- [ ] **Step 5:** `git commit -am "Use Google Calendar instead of EventKit"`

### Task 4: Join button on the reminder

**Files:**
- Modify: `Sources/NotchViewModel.swift` (`PeekMessage`, `peekSize`, `showPeek`), `Sources/NotchRootView.swift` (peek case), `Sources/NotchWindowController.swift` (`tick`, `open`), `Sources/AppDelegate.swift` (`onSoon`), `Sources/CalendarService.swift` (`checkAlerts`)

**Interfaces — Produces:** `PeekMessage.joinURL: URL? = nil`; `showPeek(_:seconds:) -> Bool` (`@discardableResult`); `onSoon: ((AgendaItem, Bool) -> Bool)?`.

- [ ] **Step 1:** `showPeek` returns false when the panel is open, or when a Join banner is up and the new message has no `joinURL`. `checkAlerts` records an alert as sent only when `onSoon` returns true, so it retries on the next check; the "starting now" window becomes 5 minutes, so it survives a short open panel or wake from sleep.
- [ ] **Step 2:** Banner with `joinURL`: icon, title line, green "Join" button (same style as `AgendaRow`, accessibility label "Join meeting"), 30 s. Join opens the URL and closes the banner. Meetings without a link keep today's 8 s text peek.
- [ ] **Step 3:** In `tick`, for a Join banner do not open on hover; set `panel.ignoresMouseEvents = false` only while the pointer is inside the banner rect, and back to `true` whenever the state is `.closed` or `.peek` otherwise.
- [ ] **Step 4:** `./scripts/build.sh --install`, sign in, create a test meeting with a Meet link 6 minutes ahead. Expect: banner at 5 min and at start; hover does not open the panel; Join opens Meet on first click; changing volume does not replace it; menu bar stays clickable after it goes; with the panel open at due time the banner appears after closing.
- [ ] **Step 5:** `git commit -am "Add Join button to meeting reminders"`

### Task 5: Docs and version

**Files:**
- Modify: `README.md` (lines 114-118, 161, 188), `Resources/Info.plist` (version `1.7.0`)

- [ ] **Step 1:** README: Google Calendar only, no Reminders; the Cloud setup steps from the spec; Keychain storage; Google added to the list of network requests.
- [ ] **Step 2:** Set `CFBundleShortVersionString` to `1.7.0`.
- [ ] **Step 3:** `./scripts/test.sh && ./scripts/build.sh`; turn off Wi-Fi with the app running and confirm meetings stay listed.
- [ ] **Step 4:** `git commit -am "1.7.0: Google Calendar meeting reminders with Join"`
