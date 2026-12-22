<p align="center">
  <img src="Resources/icon-256.png" width="140" alt="NotchAll icon">
</p>

<h1 align="center">NotchAll</h1>

<p align="center">
  A free app that turns your <b>MacBook notch</b> into a useful little control center.<br>
  Music from any app, meetings, clipboard history, screenshots, hidden menu bar icons, prayer times, CPU & RAM and more, all in the notch.<br>
  <a href="https://www.nirobislam.com/notchall"><b>Website</b></a> · <a href="https://github.com/mehedi-design/mac-notch/releases/latest/download/NotchAll.zip"><b>Download</b></a> · <a href="https://www.nirobislam.com/bn/notchall">বাংলা</a>
</p>

<p align="center">
  <img src="https://www.nirobislam.com/notchall/hero.webp" alt="NotchAll open under the MacBook notch" width="900">
</p>

<p align="center">
  <a href="https://github.com/mehedi-design/mac-notch/releases/latest"><img src="https://img.shields.io/github/v/release/mehedi-design/mac-notch?label=download&color=6366f1" alt="Latest release"></a>
  <a href="https://github.com/mehedi-design/mac-notch/releases"><img src="https://img.shields.io/github/downloads/mehedi-design/mac-notch/total?color=22d3ee" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-8b5cf6" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-free%20to%20use%2C%20no%20selling-f472b6" alt="Free to use, no selling"></a>
</p>

---

![NotchAll beside the notch: music, keep awake, camera and mic dots, meeting and prayer alerts](https://www.nirobislam.com/notchall/states.webp)

Most notch apps only show music. NotchAll keeps the music and adds the things you check all day.
Move your mouse to the notch and it opens. Move away and it tucks back in.

## ✨ Features

### 🎵 Music & videos from any app
- Song, artist and artwork from **any app**: Spotify, Apple Music, YouTube in Chrome / Safari / Arc, VLC, podcasts…
- Several apps playing at once? Each one gets its own slide: swipe on the trackpad or use the arrows to switch, and control each one
- Play / pause, next, previous, and a progress bar
- While a song plays, small album art and a live equalizer sit beside the notch

### 🔔 Notifications in the notch
- New notifications from your apps (Messages, WhatsApp, Slack, Mail, Calendar…) drop out of the notch as a clean banner with the app's icon, title and a two-line message; several in a row show one after another, and a banner slides up inside the panel when it's already open
- Hover the banner to open the list; click a notification to open its app
- A bell in the panel with a count of new ones, plus Clear all, Copy text and Remove
- Needs **Full Disk Access** (System Settings › Privacy & Security › Full Disk Access) to read macOS's notification list. It's read on your Mac only; nothing is sent anywhere
- Tip: set an app's alert style to **None** in System Settings › Notifications (keep "Show in Notification Center" on) to see its alerts only in the notch

### 🕌 Prayer times, anywhere in the world
- Uses your **Mac's location** (Location Services) and **your Mac's time zone**
- Picks the right calculation method for your country automatically: Muslim World League, ISNA, Umm al-Qura, Egyptian, Karachi, Dubai, Kuwait, Qatar, Singapore, Diyanet
- Standard or Hanafi Asr (automatic by country, or choose)
- Works at high latitudes (UK, Scandinavia, Canada) with the angle-based rule
- Countdown to the next prayer, Hijri date, and a gentle notch alert when a prayer time begins
- No location? Type any city ("London, UK", "Toronto", "Dhaka") in Settings
- Don't need it? Turn prayer times off in Settings

### 📊 CPU & RAM
- Live CPU load and memory used (the same number Activity Monitor shows), plus battery level

### ⏳ Progress bars
- Browser downloads (Chrome, Safari, Firefox) show up automatically
- Any script or app can show progress in the notch:

```bash
open -g "notchall://progress?id=export&title=Video%20export&value=42"   # 42%
open -g "notchall://progress?id=export&done=1"                            # finished
# or use the helper: scripts/notchall-progress export "Video export" 42
```

### 🗂 File shelf
- Drag files onto the notch to keep them handy, drag them out anywhere later
- Quick Look thumbnails, AirDrop, Show in Finder

### 📝 Quick note
- A scratchpad in the notch, saved automatically
- **Auto-save to Notes**: keeps the note synced to the Apple Notes app (so it's on your iPhone too), or save it with one click
- **New** starts a fresh note; the old one stays in Notes

### 🔋 Battery alerts
- The notch drops down when you plug in or unplug, at 20% and 10%, and when fully charged

### ⏱ Timer & Pomodoro
- Quick timers (1 min to 1 hour) and Pomodoro (25 min focus, 5 min break, a long break after 4)
- Set any time you like (hours and minutes), and your own Pomodoro lengths (focus, break, long break, sessions)
- Write what it's for ("Call the client", "Take medicine"): it shows while the timer runs and when the alarm rings
- Pick the alarm sound: a built-in macOS sound or **your own audio file** (MP3, M4A, WAV…), even a whole song
- The countdown shows beside the notch; when time is up the alarm keeps ringing until you press **Stop** (or Snooze 5 min)

### 🔊 Volume & brightness in the notch
- Change the volume or screen brightness and a small bar slides out of the notch, like on an iPhone

### 🚀 Favorite apps & folders
- Drag apps, folders or files into the Favorites tab and open them with one click from the notch

### 📶 Internet speed
- Live upload and download speed beside the notch and on the Home tab

### ☕ Keep Mac awake
- One click in the notch keeps your Mac and display awake (like `caffeinate`), for 30 min, 1 h, 2 h, 5 h or until you turn it off

### 🛡 Camera & microphone guard
- A green dot (camera) or orange dot (mic) appears beside the notch while they're in use
- The notch tells you when they turn on, and which app is using the microphone (macOS 14.4+)

### 📸 Screenshot shelf
- Every new screenshot or screen recording lands on the Shelf, ready to drag into any app
- Files sit in a grid that wraps onto new rows, so nothing hides off to the side
- **Select many at once**: click files to pick them (⌘-click or Shift-click work too), then move them to a folder, AirDrop, copy or remove them together
- **Folders**: make folders, drag files onto them, rename and color them, or press **Sort** to put loose files into Images, Videos, Audio, Documents and more

### 📋 Clipboard history
- The last 100 texts you copied, searchable; click one to copy it again
- Stored only on your Mac; passwords from password managers are skipped

### 📅 Google Calendar meetings
- What's coming up today and tomorrow from the calendars ticked in your Google Calendar (read-only)
- A heads-up in the notch before each meeting and when it starts, with a **Join** button for Zoom, Google Meet, Teams, Webex links

One-time setup, with your own Google Cloud OAuth client:
1. In [Google Cloud Console](https://console.cloud.google.com/), create a project and enable the **Google Calendar API**.
2. Configure the OAuth consent screen, then set its publishing status to **In production** (in "Testing", Google signs you out every 7 days).
3. Create an **OAuth client ID** of type **Desktop app**.
4. In NotchAll Settings › Google Calendar, paste the client ID and secret and click **Sign in with Google**. Google warns that the app is unverified; that is expected for your own client.

The client ID, secret and sign-in token are kept in your Mac's Keychain. After an update macOS may ask for access to that item: choose **Always Allow**.

### 🫥 Icons hidden behind the notch
- A full menu bar hides some icons behind the notch. NotchAll lists them so you can click them again
- Needs Accessibility access (System Settings › Privacy & Security › Accessibility)

### 🔄 Auto-update
- NotchAll checks GitHub Releases and updates itself (you can turn this off in Settings)

## 📦 Install

**One line in Terminal:**

```bash
curl -fsSL https://raw.githubusercontent.com/mehedi-design/mac-notch/main/scripts/install.sh | bash
```

**Or manually:** download [NotchAll.zip](https://github.com/mehedi-design/mac-notch/releases/latest/download/NotchAll.zip), unzip, and move **NotchAll.app** to Applications.

### "Apple could not verify NotchAll…"

NotchAll is free and isn't notarized by Apple (that needs a paid Apple developer account), so the first time you open a downloaded copy, macOS shows **"NotchAll" Not Opened**. The app is safe; you only need to allow it once:

1. In that message, click **Done** (not *Move to Trash*).
2. Make sure **NotchAll.app** is in your **Applications** folder.
3. Open **System Settings › Privacy & Security** and scroll down to **Security**.
4. Next to *"NotchAll" was blocked…*, click **Open Anyway** and enter your Mac password.
5. Open NotchAll again and click **Open**.

On macOS 15 Sequoia and later, right-click › Open no longer skips this message, so use the steps above.

**Faster:** run this once in Terminal instead, then open NotchAll normally:

```bash
xattr -dr com.apple.quarantine /Applications/NotchAll.app
```

The one-line Terminal install above doesn't show this message at all. You only do this once: later updates install themselves.

On first launch macOS will ask for:
- **Location**: for accurate prayer times (optional, you can type a city instead)
- **Automation for Spotify / Music**: only if the now-playing adapter isn't available
- **Downloads folder**: to show download progress
- **Desktop folder**: to put new screenshots on the Shelf
- **Accessibility** (only if you use it): to show menu bar icons hidden behind the notch.
- **Full Disk Access** (only if you want notifications in the notch): to read the Mac's notification list, on your Mac only.
  Because NotchAll isn't signed with a paid Apple certificate, macOS may ask again after an update: turn NotchAll off and on in Accessibility settings.

Works on any Mac with macOS 14 Sonoma or later. On Macs without a notch it shows a small virtual notch at the top of the screen.

## 🛠 Build from source

```bash
git clone https://github.com/mehedi-design/mac-notch.git
cd mac-notch
./scripts/build.sh            # builds build/NotchAll.app and dist/NotchAll.zip
./scripts/build.sh --install  # builds and installs to /Applications
```

Needs Xcode or the Command Line Tools (`xcode-select --install`), plus `cmake` (`brew install cmake`) for music from any app.

## 🚀 Releasing

Bump `CFBundleShortVersionString` in `Resources/Info.plist` and push to `main`.
GitHub Actions builds a universal app and publishes the release. Everyone's NotchAll updates itself within a few hours.

## Notes

- macOS 15.4+ hides "now playing" from third-party apps. NotchAll uses the open-source [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause), which reads it through the system's own `/usr/bin/perl`. If a future macOS breaks this, NotchAll falls back to Spotify and Apple Music only.
- Prayer times are calculated on your Mac, no internet needed. Local mosque timetables can differ by a few minutes.
- Nothing is collected or sent anywhere. The only network requests are the update check (GitHub), Google (sign-in and reading your calendar, only if you sign in) and, in the Spotify fallback mode, album art from Spotify.

## About the author

NotchAll is made by **Nirob Islam** (Md. Nurunnabi Islam Nirob) in Bogura, Bangladesh.
[Website](https://www.nirobislam.com) · [Email](mailto:nirob@nirobislam.com) · [Facebook](https://www.facebook.com/mdnurunnabiislamniroob) · [YouTube](https://www.youtube.com/@mdnurunnabiislamnirob) · [Instagram](https://www.instagram.com/niru_bhai_0) · [LinkedIn](https://www.linkedin.com/in/md-nurunnabi-islam-nirob-941848213) · [X](https://x.com/nirob_islambd) · [TikTok](https://www.tiktok.com/@niru.vai)

## License

**Free to use, not for sale.** You can use NotchAll for free, at home or at work, read and change the code, and share it for free. Bug reports, ideas and pull requests are welcome. Selling NotchAll, or anything built mainly on it, is not allowed without written permission from the author: that is copyright infringement and may lead to legal action. See [LICENSE](LICENSE) (MIT + Commons Clause).

© 2026 Nirob Islam
