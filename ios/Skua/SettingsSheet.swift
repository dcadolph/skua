import SwiftUI
#if os(iOS)
import UIKit
#endif
import WeatherKit

// SettingsSheet is the app's control panel: units, alerts, haptics, smart
// layouts, the app icon gallery, and about.
struct SettingsSheet: View {
    // style owns the everyday theme.
    @ObservedObject var style: StyleStore
    // forecastSource is the source string of the last loaded forecast, if any.
    let forecastSource: String?
    // forecast is the last loaded forecast, which the complication builder's
    // previews read.
    var forecast: Forecast? = nil
    // placeName names the place the forecast is for.
    var placeName = ""
    // location knows whether the system allows the device's own location.
    @ObservedObject var location: LocationProvider
    // alerts is the system's answer for notifications.
    @ObservedObject var alerts: AlertsAccess
    // calendar is the calendar and the system's answer for it.
    @ObservedObject var calendar: CalendarStore
    // onChanged fires after any setting that affects the dashboard, so the
    // caller can reload.
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var imperial = imperialUnits()
    @State private var notify = UserDefaults.standard.object(forKey: "skua.notify") as? Bool ?? true
    // rainAlerts mirrors the rain-starting-soon notification setting.
    @State private var rainAlerts = UserDefaults.standard.object(forKey: RainAlert.enabledKey) as? Bool ?? true
    // rainActivity mirrors the rain countdown Live Activity setting.
    @State private var rainActivity = UserDefaults.standard.object(forKey: RainActivity.enabledKey) as? Bool ?? true
    #if os(iOS)
    // activitiesOn is whether the system allows Skua's Live Activities.
    @State private var activitiesOn = RainActivityController.permitted
    @Environment(\.scenePhase) private var scenePhase
    #endif
    @State private var haptics = UserDefaults.standard.object(forKey: "skua.haptics") as? Bool ?? true
    @State private var smartStorm = UserDefaults.standard.bool(forKey: "skua.smartstorm")
    #if os(iOS)
    @State private var activeIcon = UIApplication.shared.alternateIconName
    #endif
    @State private var attribution: WeatherAttribution?
    @Environment(\.colorScheme) private var colorScheme

    // icons is the gallery: bundle icon name to display name, nil for primary.
    private let icons: [(name: String?, label: String, preview: String)] = [
        (nil, "Cloud Perch", "CloudPerch"),
        ("Bolt", "Sky Punch", "Bolt"),
        ("Ember", "Ember", "Ember"),
    ]

    var body: some View {
        NavigationStack {
            Group {
                #if os(macOS)
                Form { rows }
                    .formStyle(.grouped)
                    .toggleStyle(.switch)
                #else
                List { rows }
                #endif
            }
            .pageList()
            .task {
                calendar.refresh()
                await alerts.refresh()
                if forecastSource == WeatherKitProvider.source {
                    attribution = try? await WeatherKitProvider.attribution()
                }
            }
            .navigationTitle("Settings")
            .inlineTitle()
            #if os(iOS)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { activitiesOn = RainActivityController.permitted }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            #endif
            .onChange(of: imperial) { v in
                UserDefaults.standard.set(v, forKey: "skua.imperial")
                SharedStore.shareUnits()
                Self.edited()
                Haptics.tick()
                onChanged()
            }
            .onChange(of: notify) { v in
                UserDefaults.standard.set(v, forKey: "skua.notify")
                Self.edited()
            }
            .onChange(of: rainAlerts) { v in
                UserDefaults.standard.set(v, forKey: RainAlert.enabledKey)
                Self.edited()
            }
            .onChange(of: rainActivity) { v in
                UserDefaults.standard.set(v, forKey: RainActivity.enabledKey)
                #if os(iOS)
                if !v { Task { await RainActivityController.endAll() } }
                #endif
            }
            .onChange(of: haptics) { v in
                UserDefaults.standard.set(v, forKey: "skua.haptics")
            }
            .onChange(of: smartStorm) { v in
                UserDefaults.standard.set(v, forKey: "skua.smartstorm")
                onChanged()
            }
        }
        .preferredColorScheme(Theme.pageScheme)
    }

    // edited passes a change to a shared setting on to the watch.
    private static func edited() {
        #if os(iOS)
        WatchLink.shared.settingsEdited()
        #endif
    }

    // rows are the settings, grouped by section.
    @ViewBuilder
    private var rows: some View {
        #if os(macOS)
        MacPlacesSection()
        #endif
        Section("General") {
            HStack(spacing: 10) {
                chip("ruler.fill", Theme.blue)
                Text("Units")
                Spacer()
                Picker("", selection: $imperial) {
                    Text("°F, mph").tag(true)
                    unitText("°C, km/h").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
            Toggle(isOn: alertSwitch($notify, needs: [alerts.permission])) {
                HStack(spacing: 10) {
                    chip("bell.badge.fill", Theme.warn)
                    Text("Severe weather alerts")
                }
            }
            .tint(Theme.accent)
            .disabled(alerts.permission == .refused)
            Toggle(isOn: alertSwitch($rainAlerts, needs: [alerts.permission, location.permission])) {
                HStack(spacing: 10) {
                    chip("cloud.rain.fill", Theme.rain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rain starting soon")
                        if location.permission != .allowed {
                            Text("Rain alerts need your location.")
                                .font(.caption)
                                .foregroundStyle(Theme.pageMuted)
                        }
                    }
                }
            }
            .tint(Theme.accent)
            .disabled(!notify || alerts.permission == .refused || location.permission != .allowed)
            if alerts.permission == .refused {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notifications are off for Skua in your device's settings.")
                        .font(.footnote)
                        .foregroundStyle(Theme.pageMuted)
                    settingsButton(.alerts)
                }
            }
            calendarRow
            #if os(iOS)
            countdownRow
            #endif
            Toggle(isOn: $haptics) {
                HStack(spacing: 10) {
                    chip("waveform", Theme.teal)
                    Text("Haptics")
                }
            }
            .tint(Theme.accent)
        }
        #if os(iOS)
        Section {
            NavigationLink {
                DesignBuilderView(forecast: forecast, place: placeName)
            } label: {
                HStack(spacing: 10) {
                    chip("applewatch", Theme.rain)
                    Text("Watch complications")
                }
            }
        } footer: {
            Text("Make your own complications from rings, gauges, and bars, and send them to your watch.")
        }
        #endif
        Section {
            Toggle(isOn: $smartStorm) {
                HStack(spacing: 10) {
                    chip("cloud.bolt.rain.fill", Theme.violet)
                    Text("Smart storm layout")
                }
            }
            .tint(Theme.accent)
        } footer: {
            Text("When rain or storms are active, the dashboard switches itself to the Stormrider layout, then back when it clears.")
        }
        Section {
            ForEach(Palette.all, id: \.id) { p in
                Button {
                    style.setTheme(p.id)
                    Self.edited()
                    Haptics.tick()
                } label: {
                    HStack(spacing: 12) {
                        HStack(spacing: 0) {
                            p.ground
                            p.surface
                            p.text
                            p.accent
                        }
                        .frame(width: 44, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(p.name)
                            .foregroundStyle(Theme.pageText)
                        Spacer()
                        if style.themeID == p.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
        } header: {
            Text("Palette")
        } footer: {
            Text("Colors for every screen, the widgets, and the watch. Tinted watch faces use the face's own color.")
        }
        #if os(iOS)
        Section("App icon") {
            ForEach(icons, id: \.label) { icon in
                Button {
                    UIApplication.shared.setAlternateIconName(icon.name)
                    activeIcon = icon.name
                    Haptics.tick()
                } label: {
                    HStack(spacing: 12) {
                        if let img = UIImage(named: icon.preview) {
                            Image(uiImage: img)
                                .resizable()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        Text(icon.label)
                            .foregroundStyle(Theme.pageText)
                        Spacer()
                        if activeIcon == icon.name {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
        }
        #endif
        if forecastSource == WeatherKitProvider.source {
            Section("Weather data") {
                if let attribution {
                    VStack(alignment: .leading, spacing: 8) {
                        AsyncImage(
                            url: colorScheme == .dark
                                ? attribution.combinedMarkDarkURL
                                : attribution.combinedMarkLightURL
                        ) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(height: 16)
                        Link("Other data sources", destination: attribution.legalPageURL)
                            .font(.footnote)
                    }
                } else {
                    Text("Apple Weather")
                        .foregroundStyle(Theme.pageMuted)
                }
            }
        }
        Section("About") {
            HStack(spacing: 10) {
                chip("bird.fill", Theme.accent)
                Text("Skua")
                Spacer()
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    .foregroundStyle(Theme.pageMuted)
            }
            Link(destination: URL(string: "https://skuaweather.com")!) {
                HStack(spacing: 10) {
                    chip("globe", Theme.blue)
                    Text("skuaweather.com")
                }
            }
            Text("A skua is a stout seabird that rides storm fronts and fears nothing in the sky. Fitting.")
                .font(.footnote)
                .foregroundStyle(Theme.pageMuted)
        }
    }

    // alertSwitch is an alert switch as it stands: On only when the setting is
    // on and the system allows what the alert needs. Only a tap writes the
    // setting, and the first tap to On raises the system's question.
    private func alertSwitch(_ stored: Binding<Bool>, needs: [Permission?]) -> Binding<Bool> {
        let shown = AlertSwitch.shown(stored: stored.wrappedValue, needs: needs)
        return Binding { shown } set: { on in
            stored.wrappedValue = on
            if on, alerts.permission == .notAsked {
                Task { await alerts.ask() }
            }
        }
    }

    #if os(iOS)
    // countdownRow is the rain countdown as it stands: On only when the setting
    // is on and nothing blocks it. Only a tap writes the setting.
    @ViewBuilder
    private var countdownRow: some View {
        let state = CountdownSwitch(stored: rainActivity, location: location.permission, activities: activitiesOn)
        Toggle(isOn: Binding { state.shown } set: { rainActivity = $0 }) {
            HStack(spacing: 10) {
                chip("timer", Theme.rain)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rain countdown")
                    Text(state.block?.text ?? "On the Lock Screen while rain starts or stops within the hour.")
                        .font(.caption)
                        .foregroundStyle(Theme.pageMuted)
                }
            }
        }
        .tint(Theme.accent)
        .disabled(state.block != nil)
        if state.block == .activities {
            settingsButton(.activities)
        }
    }
    #endif

    // calendarRow says whether Skua reads the calendar, with the way to change
    // it.
    private var calendarRow: some View {
        HStack(spacing: 10) {
            chip("calendar", Theme.cyan)
            Text("Calendar")
            Spacer()
            Text(calendar.permission == .allowed ? "Connected" : "Off")
                .foregroundStyle(Theme.pageMuted)
            switch calendar.permission {
            case .allowed: EmptyView()
            case .notAsked:
                Button(AskAction.connectCalendar.label) { calendar.request() }
                    .buttonStyle(.borderless)
            case .refused: settingsButton(.calendar)
            }
        }
    }

    // settingsButton opens the device's own settings.
    private func settingsButton(_ page: SystemSettings) -> some View {
        Button("Open Settings") { page.open() }
            .buttonStyle(.borderless)
    }

    // chip is the colored icon square that gives settings rows identity.
    private func chip(_ icon: String, _ tint: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(tint, in: RoundedRectangle(cornerRadius: 7))
    }
}
