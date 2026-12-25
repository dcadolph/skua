import SwiftUI
import WeatherKit
import WidgetKit

// SettingsView is the watch's small settings screen: the place it follows,
// the units, the palette, the rain alert switches, and the Apple Weather credit. Units, palette,
// and alerts are the same settings the phone has, so a change on either side reaches the other.
struct SettingsView: View {
    @EnvironmentObject private var store: WatchStore
    // choice is the place the watch follows.
    @State private var choice = WatchPrefs.choice
    // settings are the shared settings as edited here.
    @State private var settings = WatchPrefs.settings
    // context is the phone's last word, for its places and when it came.
    private let context = WatchPrefs.context
    // attribution is Apple's required WeatherKit credit, nil until loaded.
    @State private var attribution: WeatherAttribution?
    // mayPost reports whether the watch may post notifications, nil until read.
    @State private var mayPost: Bool?

    var body: some View {
        List {
            Section("Place") {
                Picker("Weather for", selection: $choice) {
                    Text("Here").tag(WatchPlaceChoice.here)
                    if let shown = context?.shown {
                        Text("iPhone: \(shown.name)").tag(WatchPlaceChoice.phone)
                    }
                    ForEach(context?.places ?? [], id: \.self) { p in
                        Text(p.name).tag(WatchPlaceChoice.saved(p))
                    }
                }
            }
            Section {
                NavigationLink("My designs") { DesignsView() }
            } header: {
                Text("Complications")
            } footer: {
                Text("Make designs in Skua on your iPhone, then pick one when you edit a watch face.")
            }
            Section("Units") {
                Picker("Units", selection: $settings.imperial) {
                    Text("°F, mph").tag(true)
                    unitText("°C, km/h").tag(false)
                }
            }
            Section {
                Picker("Palette", selection: $settings.palette) {
                    ForEach(Palette.all, id: \.id) { p in
                        Text(p.name).tag(p.id)
                    }
                }
            } header: {
                Text("Palette")
            } footer: {
                Text("Tinted watch faces use the face's own color.")
            }
            Section {
                Toggle("Weather alerts", isOn: $settings.severeAlerts)
                Toggle("Rain starting soon", isOn: $settings.rainAlerts)
                    .disabled(!settings.severeAlerts)
            } header: {
                Text("Alerts")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let note = Self.alertNote(context, settings: settings, mayPost: mayPost, now: Date()) { Text(note) }
                    Text("Warnings come from the National Weather Service and cover the United States.")
                    Text("With your iPhone away, warnings can arrive late. Don't rely on Skua alone in an emergency.")
                }
            }
            Section("Weather data") {
                if let attribution {
                    AsyncImage(url: attribution.combinedMarkDarkURL) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Text("Apple Weather")
                    }
                    .frame(height: 14)
                    .accessibilityLabel("Apple Weather")
                    Link("Legal", destination: attribution.legalPageURL)
                } else {
                    Text("Apple Weather")
                }
            }
        }
        .navigationTitle("Settings")
        .task { mayPost = await Permission.alerts() == .allowed }
        .task { attribution = try? await WeatherKitProvider.attribution() }
        .onChange(of: choice) { _, new in
            WatchPrefs.choice = new
            Task { await store.refresh(force: true) }
        }
        .onChange(of: settings) { old, new in
            guard old.imperial != new.imperial || old.severeAlerts != new.severeAlerts
                || old.rainAlerts != new.rainAlerts || old.palette != new.palette else { return }
            var edited = new
            edited.changedAt = Date()
            WatchPrefs.settings = edited
            WatchLink.shared.sendSettings(edited)
            WidgetCenter.shared.reloadAllTimelines()
            store.objectWillChange.send()
        }
    }

    // alertNote says which device posts rain alerts and warnings, and when the
    // phone was last heard from. It is nil when the phone may not post and
    // Skua's own switch is off, or the watch's permission is not read yet.
    static func alertNote(_ context: PhoneContext?, settings: SyncSettings, mayPost: Bool?, now: Date) -> String? {
        guard let context else {
            return "The watch posts rain alerts and warnings itself until your iPhone opens Skua."
        }
        if context.mayPost == false {
            guard settings.severeAlerts, let mayPost else { return nil }
            return (mayPost
                ? "Your iPhone can't post notifications for Skua, so the watch posts rain alerts and warnings itself. "
                : "Neither your iPhone nor your watch can post notifications for Skua, so no alerts will arrive. ")
                + "You can turn them on in Skua's settings on your iPhone."
        }
        let mins = max(0, Int(now.timeIntervalSince(context.sentAt) / 60))
        let heard = mins < 1 ? "just now" : mins < 60 ? "\(mins) min ago" : "\(mins / 60) hr ago"
        return "Your iPhone sends rain alerts and warnings for where you are while its forecast is current. "
            + "The watch takes over when it is not. iPhone last heard from \(heard)."
    }
}
