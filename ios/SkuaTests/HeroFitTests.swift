import SwiftUI
import XCTest

@testable import Skua

// HeroFitTests covers when the hero's conditions go under the temperature.
@MainActor
final class HeroFitTests: XCTestCase {
    private var keepUnits: Any?

    override func setUp() {
        keepUnits = UserDefaults.standard.object(forKey: "skua.imperial")
        UserDefaults.standard.set(true, forKey: "skua.imperial")
    }

    override func tearDown() {
        UserDefaults.standard.set(keepUnits, forKey: "skua.imperial")
    }

    // forecast is a day of hours from now, each a sky and a temperature in
    // Fahrenheit, with the first standing for the present.
    private func forecast(_ hours: [(String, Double)]) -> Forecast {
        let now = Date()
        let celsius = { (t: Double) in (t - 32) / 1.8 }
        let hourly = hours.enumerated().map { i, h in
            HourlyPoint(
                time: now.addingTimeInterval(Double(i) * 3600 - 60), condition: h.0, tempC: celsius(h.1),
                apparentTempC: nil, precipMM: 0, windKph: 8, windGustKph: nil, windDirDeg: nil, humidity: nil,
                pressureHPa: nil, dewPointC: nil, cloudCover: nil, uvIndex: nil, precipProb: 0)
        }
        return Forecast(
            source: "test", location: Location(lat: 30.3, lon: -97.7), moon: nil, yesterday: nil,
            current: Current(
                time: now, condition: hours[0].0, tempC: celsius(hours[0].1), apparentTempC: celsius(hours[0].1),
                precipMM: 0, windKph: 40, humidity: 70, windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10,
                visibilityKm: 10, windGustKph: 12, cloudCover: 60, isDay: true),
            minutely: nil, hourly: hourly, daily: [])
    }

    // width is the width SwiftUI gives a view with all the room it wants.
    private func width(_ view: some View, at size: DynamicTypeSize) -> CGFloat {
        UIHostingController(rootView: view.fixedSize().dynamicTypeSize(size))
            .sizeThatFits(in: CGSize(width: 5000, height: 5000)).width
    }

    // testTemperatureIsWhole measures the row's pieces as SwiftUI draws them, on
    // a 320 point phone, whose hero is 256 wide inside its margins.
    func testTemperatureIsWhole() {
        let room: CGFloat = 256
        for degrees in [78.0, 104, -12] {
            let fc = forecast([("Thunderstorms", degrees)])
            let fit = HeroFit(fc)
            for size in DynamicTypeSize.allCases where !size.isAccessibilitySize {
                let symbol = conditionSymbol("Thunderstorms", night: false)
                let mark = width(Image(systemName: symbol).font(.system(size: 34)), at: size)
                let temp = width(
                    Text("\(Int(degrees))°").font(.system(size: 80, weight: .semibold, design: .serif)), at: size)
                let words = width(Text("Thunderstorms").font(.subheadline.weight(.bold)), at: size)
                let row = mark + temp * HeroFit.leastScale + HeroFit.gaps + words
                let under = fit.under(width: room, at: size)
                if !under { XCTAssertLessThanOrEqual(row, room + 1, "\(degrees) is cut beside at \(size)") }
                if row > room + 1 { XCTAssertTrue(under, "\(degrees) at \(size)") }
                XCTAssertLessThanOrEqual(mark + 8 + temp * HeroFit.leastScale, room, "\(degrees) is cut above at \(size)")
            }
        }
    }

    // testChoiceHoldsAcrossHours checks a storm late in the day decides the
    // layout for every hour, and a mild day keeps the row.
    func testChoiceHoldsAcrossHours() {
        let mild = [(String, Double)](repeating: ("Clear", 78), count: 20)
        XCTAssertFalse(HeroFit(forecast(mild)).under(width: 311, at: .xxxLarge))
        for i in mild.indices {
            var day = mild
            day[i] = ("Thunderstorms", 104)
            let fit = HeroFit(forecast(day))
            XCTAssertTrue(fit.under(width: 311, at: .xxxLarge), "storm in hour \(i)")
            XCTAssertEqual(fit.longest, "Thunderstorms")
        }
        // An hour past the scrubber's reach decides nothing.
        let far = [(String, Double)](repeating: ("Clear", 78), count: 30) + [("Thunderstorms", 104)]
        XCTAssertFalse(HeroFit(forecast(far)).under(width: 311, at: .xxxLarge))
    }
}
