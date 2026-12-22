# Google Calendar meeting reminders

## Intent
The Apple (on-device) calendar setup does not work for the only user of this fork.
Meetings should come straight from their Google account, with a Join button on the reminder.

## Goals
- Sign in with one Google account inside NotchAll.
- Show today's and tomorrow's meetings; remind before and at start, with Join.

## Non-goals / anti-goals
- No event creation or editing, no multiple accounts, no public distribution or Google verification.
- No secrets in the repo. No third-party dependencies or package manager.

## Constraints
- Build is plain `swiftc` (`scripts/build.sh`), macOS 14+, universal.

## Approaches
1. **Own OAuth (loopback + PKCE) with Apple frameworks** — chosen. Small, no build changes.
2. Google Sign-In / AppAuth SDK — needs a package manager and a reworked build.
3. macOS Internet Accounts sync into EventKit — no code, but keeps the setup the user wants gone.

## Decided
- Settings: paste OAuth client ID and secret ("Desktop app" client), Sign in / Sign out.
  Credentials and refresh token live in the Keychain.
- Scope `calendar.readonly`. Calendars ticked in Google Calendar. Refresh every minute and on wake.
  Declined and cancelled events hidden.
- Calendar tab keeps its look; Join for Meet, Zoom, Teams (and the other hosts already recognised).
- Heads-up and "starting now" banners get a Join button, stay 30 s, and hovering them does not open the panel.
- Expired or revoked sign-in shows "Sign in again". Offline keeps the last loaded meetings.
- EventKit, its permission strings and Apple Reminders are removed.

## Google Cloud setup (once, by the user)
Create a project, enable the Google Calendar API, configure the consent screen, publish it
**In production** (in "Testing" the sign-in expires every 7 days), create a "Desktop app" OAuth client.
The "unverified app" warning on first sign-in is expected.

## Left to the builder
File layout, error wording, banner layout.
