import SwiftUI
import WeatherKit

// WeatherCredit is Apple's required WeatherKit attribution: the Apple Weather
// mark and a link to its legal page, shown under the cards whenever the
// forecast on screen came from Apple Weather.
struct WeatherCredit: View {
    // source is the source of the forecast on screen, which decides the credit.
    let source: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    var body: some View {
        if source == WeatherKitProvider.source {
            HStack(spacing: 10) {
                if let attribution {
                    AsyncImage(
                        url: colorScheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL
                    ) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Text("Apple Weather").typeFont(size: 12)
                    }
                    .frame(height: 14)
                    .accessibilityLabel("Apple Weather")
                    Link("Legal", destination: attribution.legalPageURL)
                        .typeFont(size: 12)
                } else {
                    Text("Apple Weather").typeFont(size: 12)
                }
            }
            .foregroundStyle(Theme.pageMuted)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .task { attribution = try? await WeatherKitProvider.attribution() }
        }
    }
}
