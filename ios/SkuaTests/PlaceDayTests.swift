import XCTest

@testable import Skua

// PlaceDayTests covers day names for a place in another time zone.
final class PlaceDayTests: XCTestCase {
    // testNamesTomorrowByThePlace checks that a forecast day, which starts at the
    // place's midnight, is named by the place's calendar and lands on the same
    // calendar day on the device, east and west of it.
    func testNamesTomorrowByThePlace() throws {
        let keep = PlaceClock.zone
        defer { PlaceClock.zone = keep }
        for hours in [-10, -5, 0, 5, 13] {
            PlaceClock.zone = try XCTUnwrap(TimeZone(secondsFromGMT: hours * 3600))
            let cal = PlaceClock.calendar
            let today = cal.startOfDay(for: Date())
            let names = try (0...2).map { n in
                FlightWeek.shortDay(try XCTUnwrap(cal.date(byAdding: .day, value: n, to: today)))
            }
            XCTAssertEqual(names.map { $0 == "Tmrw" }, [false, true, false], "\(hours)")
            let there = cal.dateComponents([.year, .month, .day], from: today)
            let here = Calendar.current.dateComponents([.year, .month, .day], from: PlaceClock.deviceDay(today))
            XCTAssertEqual(there, here, "\(hours)")
        }
    }
}
