#if os(iOS)
import AppIntents
import SwiftUI
import WidgetKit

// RadarControl is a Control Center button that opens Skua on the radar.
@available(iOS 18.0, *)
struct RadarControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlSnapshot.radarKind) {
            ControlWidgetButton(action: OpenURLIntent(AppLink.radar.url)) {
                Label("Skua radar", systemImage: "cloud.rain.fill")
            }
        }
        .displayName("Skua radar")
        .description("Open Skua on the rain radar.")
    }
}

// NowControl is a Control Center button that shows the temperature and sky
// where Skua last looked and opens the forecast.
@available(iOS 18.0, *)
struct NowControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlSnapshot.nowKind, provider: NowControlProvider()) { label in
            ControlWidgetButton(action: OpenURLIntent(AppLink.forecast.url)) {
                Label {
                    Text(label.title)
                    Text(label.subtitle)
                } icon: {
                    Image(systemName: label.symbol)
                }
            }
        }
        .displayName("Skua weather")
        .description("The temperature and sky where Skua last looked.")
    }
}

// NowControlProvider reads the snapshot the app left in the App Group.
@available(iOS 18.0, *)
struct NowControlProvider: ControlValueProvider {
    // previewValue is the stand-in the controls gallery shows.
    var previewValue: ControlSnapshot.Label {
        ControlSnapshot.Label(title: "72° Outside", subtitle: "Clear", symbol: "sun.max.fill")
    }

    // currentValue is the label for the stored snapshot now.
    func currentValue() async throws -> ControlSnapshot.Label {
        ControlSnapshot.label(ControlSnapshot.saved(), now: Date(), hasPlace: SharedStore.lastLocation() != nil)
    }
}
#endif
