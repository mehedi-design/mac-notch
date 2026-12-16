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
    @AppStorage("alwaysWings") private var alwaysWings = false
    @AppStorage("batteryAlerts") private var batteryAlerts = true
    @AppStorage("prayerAlerts") private var prayerAlerts = true
    @AppStorage("showPrayer") private var showPrayer = true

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
                Toggle("Battery alerts (charger, low, full)", isOn: $batteryAlerts)
            }

            Section("Updates") {
                Toggle("Install updates automatically", isOn: Binding(get: { updater.autoInstall },
                                                                      set: { updater.autoInstall = $0 }))
                HStack {
                    Text("Version \(updater.currentVersion)").foregroundStyle(.secondary)
                    Spacer()
                    if updater.updateAvailable && !updater.autoInstall {
                        Button("Install \(updater.latestVersion ?? "")") { updater.install() }
                    }
                    Button("Check now") { updater.check(manual: true) }
                        .disabled(updater.working)
                }
                if !updater.status.isEmpty {
                    Text(updater.status).font(.caption).foregroundStyle(.secondary)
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
        .frame(width: 480, height: 640)
    }
}
