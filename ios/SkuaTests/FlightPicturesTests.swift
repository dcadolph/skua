import SwiftUI
import XCTest

@testable import Skua

// FlightPicturesTests draws the Flight Plan card and its sheets at three text
// sizes, into the folder named by SKUA_FLIGHT_DIR, for a person to look over
// and to compare with another build. Without it the drawing is skipped.
@MainActor
final class FlightPicturesTests: XCTestCase {
    // top is the start of an hour a little ahead of now, so every hour is still to come.
    private let top = Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 / 3600).rounded(.up) + 1) * 3600)

    // hour builds one forecast hour.
    private func hour(_ time: Date, _ condition: String, chance: Int) -> HourlyPoint {
        HourlyPoint(
            time: time, condition: condition, tempC: 20, apparentTempC: 21, precipMM: 0, windKph: 8, windGustKph: 12,
            windDirDeg: nil, humidity: nil, pressureHPa: nil, dewPointC: nil, cloudCover: nil, uvIndex: nil,
            precipProb: chance)
    }

    // forecast is a stormy day with no safe hour, its chances counting down from
    // chance, then a week of the longest labels.
    private func forecast(chance: Int) -> Forecast {
        let now = Date()
        let today = (0..<9).map { hour(top.addingTimeInterval(Double($0) * 3600), "Thunderstorms", chance: chance - $0 % 3 * 3) }
        let week = ["Thunderstorms", "Heavy Snow", "Heavy Rain", "Clear", "Freezing Rain", "Partly Cloudy"]
        let midnight = Calendar.current.startOfDay(for: now)
        let days = week.enumerated().map { i, condition in
            let start = midnight.addingTimeInterval(Double(i + 1) * 86400)
            return DailyPoint(
                date: start.addingTimeInterval(12 * 3600), sunrise: start.addingTimeInterval(7 * 3600),
                sunset: start.addingTimeInterval(19 * 3600), condition: condition, highC: condition == "Clear" ? 41 : 22,
                lowC: 12, apparentHighC: nil, apparentLowC: nil, uvIndexMax: 8, precipSumMM: nil, windMaxKph: 30,
                windGustMaxKph: nil, daylightSec: nil, precipProb: condition == "Clear" ? 0 : 60)
        }
        let skies = ["Partly Cloudy", "Thunderstorms", "Freezing Rain", "Clear"]
        let tomorrow = (8..<18).map {
            hour(midnight.addingTimeInterval(86400 + Double($0) * 3600), skies[$0 % 4], chance: $0 % 4 == 3 ? 0 : 45)
        }
        return Forecast(
            source: "test", location: Location(lat: 30.3, lon: -97.7), moon: nil, yesterday: nil,
            current: Current(
                time: now, condition: "Cloudy", tempC: 20, apparentTempC: 21, precipMM: 0, windKph: 8, humidity: 70,
                windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10, visibilityKm: 10, windGustKph: 12,
                cloudCover: 60, isDay: true),
            minutely: nil, hourly: today + tomorrow.filter { $0.time > top.addingTimeInterval(9 * 3600) },
            daily: [
                DailyPoint(
                    date: now, sunrise: now.addingTimeInterval(-3600), sunset: top.addingTimeInterval(9 * 3600),
                    condition: "Thunderstorms", highC: 20, lowC: 12, apparentHighC: nil, apparentLowC: nil,
                    uvIndexMax: 3, precipSumMM: nil, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil,
                    precipProb: 45),
            ] + days)
    }

    // draw writes one view to a PNG at an iPhone SE's width.
    private func draw(_ view: some View, height: CGFloat, to file: URL) throws {
        // The host app sets the zone when its own weather loads, so it is set
        // again for each picture.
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
        guard let path = ProcessInfo.processInfo.environment["SKUA_FLIGHT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set SKUA_FLIGHT_DIR to draw the pictures.")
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
        let fc = forecast(chance: 36)
        let plan = Plan(
            id: UUID(), title: "Long run by the river", kind: .run, start: top.addingTimeInterval(3600), hours: 2,
            place: nil)
        let event = CalEvent(
            id: "e", title: "Quarterly planning workshop with the whole neighborhood garden committee",
            start: top.addingTimeInterval(4 * 3600), end: top.addingTimeInterval(6 * 3600),
            location: "Community center, north entrance")
        let planVerdict = try XCTUnwrap(gradeWindow(fc, start: plan.start, end: plan.end, kind: plan.kind))
        let eventVerdict = try XCTUnwrap(gradeEvent(fc, event: event))
        let day = try XCTUnwrap(FlightWeek.plans(for: fc).first)
        for (name, size, tall) in [("large", DynamicTypeSize.large, 1.0), ("xxxl", .xxxLarge, 1.6), ("ax5", .accessibility5, 4.0)] {
            func out(_ part: String) -> URL { root.appendingPathComponent("\(part)-\(name).png") }
            try draw(
                VStack {
                    FlightPlanCard(forecast: fc, plans: [plan], events: [event])
                    Spacer(minLength: 0)
                }
                .padding(16).background(Theme.page).dynamicTypeSize(size), height: 700 * tall, to: out("card"))
            try draw(
                VStack {
                    FlightPlanCard(forecast: forecast(chance: 90))
                    Spacer(minLength: 0)
                }
                .padding(16).background(Theme.page).dynamicTypeSize(size), height: 700 * tall, to: out("stay"))
            try draw(
                PlanMomentSheet(plan: plan, verdict: planVerdict, forecast: fc).dynamicTypeSize(size),
                height: 800 * tall, to: out("plan"))
            try draw(
                EventMomentSheet(event: event, verdict: eventVerdict, forecast: fc).dynamicTypeSize(size),
                height: 800 * tall, to: out("event"))
            try draw(DayPlanSheet(day: day, forecast: fc).dynamicTypeSize(size), height: 1000 * tall, to: out("day"))
        }
    }
}
