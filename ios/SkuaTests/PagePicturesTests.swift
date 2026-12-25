import SwiftUI
import XCTest

@testable import Skua

// PagePicturesTests draws the forecast page's cards at three text sizes, into
// the folder named by SKUA_PAGE_DIR, for a person to look over and to compare
// with another build. Without it the drawing is skipped.
@MainActor
final class PagePicturesTests: XCTestCase {
    // week is seven days with the widest values each column can hold.
    private var week: Forecast {
        let midnight = Calendar.current.startOfDay(for: Date())
        let skies = ["Thunderstorms", "Freezing Rain", "Partly Cloudy", "Clear", "Heavy Snow", "Rain", "Mostly Cloudy"]
        let days = skies.enumerated().map { i, sky in
            let start = midnight.addingTimeInterval(Double(i) * 86400)
            return DailyPoint(
                date: start.addingTimeInterval(12 * 3600), sunrise: start.addingTimeInterval(7 * 3600),
                sunset: start.addingTimeInterval(19 * 3600), condition: sky, highC: 40, lowC: -24.4,
                apparentHighC: nil, apparentLowC: nil, uvIndexMax: 8, precipSumMM: nil, windMaxKph: 30,
                windGustMaxKph: nil, daylightSec: nil, precipProb: 100)
        }
        return Forecast(
            source: "test", location: Location(lat: 30.3, lon: -97.7), moon: nil, yesterday: nil,
            current: Current(
                time: Date(), condition: "Cloudy", tempC: 20, apparentTempC: 21, precipMM: 0, windKph: 8, humidity: 70,
                windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10, visibilityKm: 10, windGustKph: 12,
                cloudCover: 60, isDay: true),
            minutely: nil, hourly: [], daily: days)
    }

    // tides is a day with four extremes today, at heights as wide as any.
    private var tides: Tides {
        let first = Calendar.current.startOfDay(for: Date()).addingTimeInterval(600)
        var events: [TideEvent] = []
        for i in 0..<8 {
            let high = i % 2 == 0
            let time = first.addingTimeInterval(Double(i) * 22320)
            events.append(TideEvent(time: time, type: high ? "high" : "low", heightFt: high ? 12.4 : -1.2))
        }
        return Tides(
            available: true, stationId: "1", stationName: "Miami Miamarina, Biscayne Bay", state: "FL", distanceKm: 2.1,
            datum: "MLLW", units: "ft", events: events)
    }

    // rain is 15-minute points from late morning, one for each depth.
    private func rain(_ depths: [Double]) -> [MinutelyPoint] {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(10 * 3600 + 420)
        return depths.enumerated().map { i, mm in
            MinutelyPoint(time: start.addingTimeInterval(Double(i) * 900), precipMM: mm)
        }
    }

    // showers is a day of hours whose chance of rain climbs and falls.
    private var showers: [HourlyPoint] {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(10 * 3600)
        return (0..<25).map { i in
            HourlyPoint(
                time: start.addingTimeInterval(Double(i) * 3600), condition: "Rain", tempC: 20, apparentTempC: nil,
                precipMM: 1, windKph: 8, windGustKph: nil, windDirDeg: nil, humidity: nil, pressureHPa: nil,
                dewPointC: nil, cloudCover: nil, uvIndex: nil, precipProb: 100 - abs(i - 12) * 8)
        }
    }

    // cards is each card to draw besides the 7-day one, by name.
    private var cards: [(String, AnyView)] {
        let now = Date()
        let sky = week.current
        let shore = tides
        let small: [(String, AnyView)] = [
            ("uv", AnyView(UVCard(uv: 9))),
            ("aurora", AnyView(AuroraCard(aurora: Aurora(time: now, kp: 7, level: "Strong storm", visible: false)))),
            ("wind", AnyView(WindCard(current: sky))),
            ("comfort", AnyView(ComfortCard(current: sky))),
            ("tides", AnyView(TideCard(tides: shore))),
            ("gauges", AnyView(GaugesCard(current: sky, hours: [], today: week.daily.first))),
            ("nowcast", AnyView(VStack {
                NowcastCard(minutely: rain([0, 0.6, 1.8, 2.4, 1.2, 0.4, 0, 0]))
                NowcastCard(minutely: rain([12, 18.5, 0.02, 3]))
                NowcastCard(minutely: rain([0, 0.02, 0.1, 0.15]))
            })),
            ("alerts", AnyView(VStack(spacing: 14) {
                AlertsSection(alerts: [WeatherAlert(
                    event: "Severe Thunderstorm Warning", headline: "", severity: "Severe", urgency: "Immediate",
                    area: "Travis, TX", onset: now, ends: now.addingTimeInterval(3600), description: "",
                    instruction: "")], unchecked: true)
                AlertsSection(alerts: [], unchecked: true)
            })),
            ("graph", AnyView(GraphCard(hours: showers, seriesID: "rain", onSeriesChange: { _ in }))),
            ("moon", AnyView(MoonCard(moon: MoonInfo(
                phase: 0.62, illumination: 0.86, name: "Waning gibbous", index: 5)))),
            ("title", AnyView(VStack(alignment: .leading) {
                PlaceTitle(name: "San Luis Obispo", here: true, room: 295)
                PlaceTitle(name: "Fredericksburg", here: false, room: 295)
            })),
            ("credit", AnyView(WeatherCredit(source: WeatherKitProvider.source))),
        ]
        return small + [
            ("air", AnyView(AirCard(air: AirQuality(
                time: now, category: "Unhealthy for sensitive groups", usAqi: 142, pm25: 52.4, pm10: 118, ozone: 104,
                no2: 38, uvIndex: 8)))),
            ("lightning", AnyView(LightningCard(lightning: Lightning(
                risk: "high", level: 3, imminent: true, next: now.addingTimeInterval(5400), hasNext: true,
                peakCapeJPerKg: 2850, stormHours: 11, headline: "Storms are close. Stay near shelter.")))),
            ("marine", AnyView(MarineCard(marine: Marine(
                available: true, time: now, waveHeightM: 3.4, waveDirectionDeg: 200, wavePeriodS: 12,
                swellHeightM: 3.1, swellPeriodS: 13)))),
            ("pills", AnyView(VStack(alignment: .leading, spacing: 6) {
                FactPill(icon: "umbrella.fill", tint: Theme.rain, text: "Thunderstorms likely around 4 PM, easing by 9 PM")
                FactPill(icon: "sunset.fill", tint: Theme.amber, text: "Sunset 5:42 PM, in 3h 12m")
            })),
        ]
    }

    // draw writes one view to a PNG at an iPhone SE's width.
    private func draw(_ view: some View, height: CGFloat, to file: URL) throws {
        PlaceClock.zone = .current
        let frame = CGRect(x: 0, y: 0, width: 375, height: height)
        let window = UIWindow(frame: frame)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = frame
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let png = UIGraphicsImageRenderer(size: frame.size, format: format).pngData { _ in
            host.view.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        window.isHidden = true
        try png.write(to: file)
    }

    // testDraw writes the pictures.
    func testDraw() throws {
        guard let path = ProcessInfo.processInfo.environment["SKUA_PAGE_DIR"], !path.isEmpty else {
            throw XCTSkip("Set SKUA_PAGE_DIR to draw the pictures.")
        }
        let keepUnits = UserDefaults.standard.object(forKey: "skua.imperial")
        let keepZone = PlaceClock.zone
        UserDefaults.standard.set(true, forKey: "skua.imperial")
        defer {
            UserDefaults.standard.set(keepUnits, forKey: "skua.imperial")
            PlaceClock.zone = keepZone
        }
        let root = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fc = week
        for (name, size, tall) in [("large", DynamicTypeSize.large, 1.0), ("xxxl", .xxxLarge, 1.4), ("ax5", .accessibility5, 3.5)] {
            for style in ["bars", "compact"] {
                try draw(
                    VStack {
                        DailyCard(days: fc.daily, style: style)
                        Spacer(minLength: 0)
                    }
                    .padding(16).background(Theme.page).dynamicTypeSize(size), height: 600 * tall,
                    to: root.appendingPathComponent("daily-\(style)-\(name).png"))
            }
            for (card, view) in cards {
                try draw(
                    VStack {
                        view
                        Spacer(minLength: 0)
                    }
                    .padding(16).background(Theme.page).dynamicTypeSize(size), height: 600 * tall,
                    to: root.appendingPathComponent("\(card)-\(name).png"))
            }
            UserDefaults.standard.set(false, forKey: "skua.imperial")
            for (card, view) in cards where card == "nowcast" {
                try draw(
                    VStack {
                        view
                        Spacer(minLength: 0)
                    }
                    .padding(16).background(Theme.page).dynamicTypeSize(size), height: 600 * tall,
                    to: root.appendingPathComponent("\(card)-metric-\(name).png"))
            }
            UserDefaults.standard.set(true, forKey: "skua.imperial")
        }
    }
}
