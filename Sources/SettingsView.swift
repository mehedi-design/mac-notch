import SwiftUI
import ServiceManagement

/// Holds editable settings state (SwiftUI @State is avoided so the app
/// also builds with the Command Line Tools alone).
final class SettingsModel: ObservableObject {
    @Published var cityQuery = ""
    @Published var loginEnabled = SMAppService.mainApp.status == .enabled
    @Published var loginError = ""

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = ""
        } catch {
            loginError = "Couldn't change this. Move NotchAll to the Applications folder and try again."
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @EnvironmentObject var prayer: PrayerService
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var updater: Updater
    @EnvironmentObject var clipboard: ClipboardHistory
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var menuItems: MenuBarItemsService
    @EnvironmentObject var notifications: NotificationFeed
    @AppStorage("screenshotShelf") private var screenshotShelf = true
    @AppStorage("clipboardHistory") private var clipboardHistory = true
    @AppStorage("privacyAlerts") private var privacyAlerts = true
    @AppStorage("calendarLead") private var calendarLead = 5
    @State private var googleClientID = ""
    @State private var googleSecret = ""
    @AppStorage("notchHUD") private var notchHUD = true
    @AppStorage("netSpeedWing") private var netSpeedWing = true
    @AppStorage("alwaysWings") private var alwaysWings = false
    @AppStorage("batteryAlerts") private var batteryAlerts = true
    @AppStorage("prayerAlerts") private var prayerAlerts = true
    @AppStorage("showPrayer") private var showPrayer = true
    @AppStorage("notchNotifications") private var notchNotifications = true

    var body: some View {
        Form {
            Section("Location") {
                Toggle("Use my Mac's location", isOn: Binding(get: { location.useAuto },
                                                             set: { location.useAuto = $0 }))
                LabeledContent("Current place") {
                    Text(location.placeName.isEmpty ? "Not set" : location.placeName)
                        .foregroundStyle(.secondary)
                }
                if location.denied && location.useAuto {
                    HStack {
                        Text("Location access is off for NotchAll.")
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Open Privacy Settings") { location.openPrivacySettings() }
                    }
                }
                HStack {
                    TextField("Or type a city (e.g. London, UK)",
                              text: Binding(get: { model.cityQuery }, set: { model.cityQuery = $0 }))
                        .onSubmit { location.setCity(model.cityQuery) }
                    Button("Set") { location.setCity(model.cityQuery) }
                }
                if !location.message.isEmpty {
                    Text(location.message).font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Prayer times") {
                Toggle("Show prayer times", isOn: $showPrayer)
                Picker("Calculation method", selection: Binding(get: { prayer.methodSetting },
                                                                 set: { prayer.methodSetting = $0 })) {
                    ForEach(CalcMethod.allCases) { Text($0.title).tag($0) }
                }
                if prayer.methodSetting == .auto, location.hasLocation {
                    Text("Using: \(prayer.method.title)").font(.caption).foregroundStyle(.secondary)
                }
                Picker("Asr", selection: Binding(get: { prayer.asrSetting },
                                                 set: { prayer.asrSetting = $0 })) {
                    ForEach(AsrMethod.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Notify in the notch when a prayer time begins", isOn: $prayerAlerts)
            }

            Section("Notch") {
                Toggle("Always show info beside the notch", isOn: $alwaysWings)
                Toggle("Show internet speed beside the notch", isOn: $netSpeedWing)
                Toggle("Show volume and brightness in the notch", isOn: $notchHUD)
                Toggle("Battery alerts (charger, low, full)", isOn: $batteryAlerts)
                Toggle("Alert when the camera or microphone turns on", isOn: $privacyAlerts)
                Toggle("Put new screenshots on the Shelf", isOn: $screenshotShelf)
            }

            Section("Clipboard history") {
                Toggle("Remember the last 100 copied texts (until NotchAll quits)", isOn: $clipboardHistory)
                HStack {
                    Text("Saved only on this Mac. Passwords from password managers are skipped.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear history") { clipboard.clear() }
                }
            }

            Section("Google Calendar") {
                if calendar.isConnected {
                    Picker("Heads-up before events", selection: $calendarLead) {
                        Text("Off").tag(0)
                        Text("1 minute").tag(1)
                        Text("5 minutes").tag(5)
                        Text("10 minutes").tag(10)
                        Text("15 minutes").tag(15)
                    }
                    HStack {
                        Text(calendar.status ?? "Signed in").foregroundStyle(.secondary)
                        Spacer()
                        Button("Sign out") { calendar.signOut() }
                    }
                } else {
                    TextField("Client ID", text: $googleClientID)
                    SecureField("Client secret", text: $googleSecret)
                    HStack {
                        Text(calendar.status ?? "From your Google Cloud “Desktop app” OAuth client")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Sign in with Google") {
                            calendar.signIn(clientID: googleClientID, clientSecret: googleSecret)
                        }
                        .disabled(googleClientID.isEmpty || googleSecret.isEmpty)
                    }
                }
            }
            .onAppear { (googleClientID, googleSecret) = calendar.savedClient }

            Section("Notifications") {
                Toggle("Show notifications from other apps in the notch", isOn: $notchNotifications)
                if notchNotifications {
                    HStack {
                        switch notifications.access {
                        case .ok:
                            Text("Full Disk Access: on").foregroundStyle(.secondary)
                        case .needsFullDiskAccess:
                            Text("Needs Full Disk Access to read the notification list").foregroundStyle(.orange)
                        case .unavailable:
                            Text("The notification list couldn't be read on this Mac").foregroundStyle(.orange)
                        case .unknown:
                            Text("Checking…").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if notifications.access != .ok {
                            Button("Open Settings") { notifications.openFullDiskAccessSettings() }
                            Button("Check again") { notifications.refresh() }
                        }
                    }
                    Text("Tip: to see an app's alerts only in the notch, set its alert style to None in System Settings › Notifications and keep \"Show in Notification Center\" on.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Hidden menu bar icons") {
                HStack {
                    Text(menuItems.trusted ? "Accessibility access: on" : "Needs Accessibility access")
                        .foregroundStyle(menuItems.trusted ? Color.secondary : Color.orange)
                    Spacer()
                    if !menuItems.trusted { Button("Allow") { menuItems.requestPermission() } }
                }
            }

            Section("Updates") {
                Toggle("Install updates automatically", isOn: Binding(get: { updater.autoInstall },
                                                                      set: { updater.autoInstall = $0 }))
                HStack {
                    Text("Version \(updater.currentVersion)").foregroundStyle(.secondary)
                    Spacer()
                    if updater.updateAvailable && !updater.working {
                        Button("Install \(updater.latestVersion ?? "")") { updater.install() }
                    }
                    Button("Check now") { updater.check(manual: true) }
                        .disabled(updater.working)
                }
                if !updater.status.isEmpty {
                    Text(updater.status).font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("About") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NotchAll \(updater.currentVersion)").font(.headline)
                        Text("Made by \(Author.name) (\(Author.fullName))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(Author.links.indices, id: \.self) { i in
                        let link = Author.links[i]
                        Link(destination: link.2) {
                            Label(link.0, systemImage: link.1).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }

            Section("App") {
                Toggle("Open NotchAll at login", isOn: Binding(get: { model.loginEnabled },
                                                               set: { model.setLogin($0) }))
                if !model.loginError.isEmpty {
                    Text(model.loginError).font(.caption).foregroundStyle(.red)
                }
                Text("Show a progress bar from any script:\nopen -g \"notchall://progress?id=job&title=Export&value=42\"")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack {
                    Link("GitHub", destination: URL(string: "https://github.com/\(Updater.repo)")!)
                    Spacer()
                    Button("Quit NotchAll") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 700)
    }
}
