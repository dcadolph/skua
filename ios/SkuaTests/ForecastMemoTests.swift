import XCTest
@testable import Skua

// ForecastMemoTests checks the memo rolls days forward and only answers with a
// forecast from exactly yesterday.
final class ForecastMemoTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    // Test 0: A first visit has no yesterday.
    func testFirstVisit() {
        let e = ForecastMemo.next(nil, json: "a", now: date(4, 8), calendar: calendar)
        XCTAssertEqual(e, ForecastMemo.Entry(day: "2026-12-04", json: "a", firstJSON: "a", firstAt: date(4, 8)))
        XCTAssertNil(ForecastMemo.yesterday(e, now: date(4, 8), calendar: calendar))
    }

    // Test 1: Later the same day replaces the latest and keeps no prior.
    func testSameDay() {
        var e = ForecastMemo.next(nil, json: "a", now: date(4, 8), calendar: calendar)
        e = ForecastMemo.next(e, json: "b", now: date(4, 20), calendar: calendar)
        XCTAssertEqual(e.json, "b")
        XCTAssertEqual(e.firstJSON, "a")
        XCTAssertEqual(e.firstAt, date(4, 8))
        XCTAssertNil(e.priorJSON)
    }

    // Test 2: The next day answers with yesterday's last forecast.
    func testNextDay() {
        var e = ForecastMemo.next(nil, json: "a", now: date(4, 8), calendar: calendar)
        e = ForecastMemo.next(e, json: "b", now: date(4, 20), calendar: calendar)
        e = ForecastMemo.next(e, json: "c", now: date(5, 7), calendar: calendar)
        XCTAssertEqual(ForecastMemo.yesterday(e, now: date(5, 7), calendar: calendar), "b")
        e = ForecastMemo.next(e, json: "d", now: date(5, 12), calendar: calendar)
        XCTAssertEqual(ForecastMemo.yesterday(e, now: date(5, 12), calendar: calendar), "b")
        XCTAssertEqual(e.firstJSON, "c")
        XCTAssertEqual(e.firstAt, date(5, 7))
    }

    // Test 3: A gap of days is not "yesterday".
    func testGap() {
        var e = ForecastMemo.next(nil, json: "a", now: date(1, 8), calendar: calendar)
        e = ForecastMemo.next(e, json: "b", now: date(4, 8), calendar: calendar)
        XCTAssertNil(ForecastMemo.yesterday(e, now: date(4, 8), calendar: calendar))
    }

    // Test 4: record keeps places apart on disk.
    func testRecordPerPlace() {
        let saved = ForecastMemo.fileURL
        ForecastMemo.fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("memo.json")
        defer { ForecastMemo.fileURL = saved }
        _ = ForecastMemo.record("austin-1", place: "30.27,-97.74", now: date(4, 8), calendar: calendar)
        _ = ForecastMemo.record("denver-1", place: "39.74,-104.99", now: date(4, 8), calendar: calendar)
        let got = ForecastMemo.record("austin-2", place: "30.27,-97.74", now: date(5, 8), calendar: calendar)
        XCTAssertEqual(got, ForecastMemo.Recall(yesterday: "austin-1", first: "austin-2", firstAt: date(5, 8)))
    }
}
