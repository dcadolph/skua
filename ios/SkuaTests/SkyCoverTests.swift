import XCTest

@testable import Skua

// SkyCoverTests holds the hero sky's cloud cover to the forecast: the percent
// wins where the data has one, and the condition's words fill in where not.
final class SkyCoverTests: XCTestCase {

    func testPercentWinsOverTheCondition() {
        XCTAssertEqual(SkyCover.from(condition: "Mostly Cloudy", percent: 20).fraction, 0.2, accuracy: 1e-9)
        XCTAssertEqual(SkyCover.from(condition: "Clear", percent: 90).fraction, 0.9, accuracy: 1e-9)
    }

    func testPercentIsClampedToTheSky() {
        XCTAssertEqual(SkyCover.from(condition: "Cloudy", percent: 140).fraction, 1)
        XCTAssertEqual(SkyCover.from(condition: "Cloudy", percent: -5).fraction, 0)
    }

    func testConditionFillsInAMissingPercent() {
        let cases: [(String, Double)] = [
            ("Clear", 0), ("Mostly Clear", 0.15), ("Partly Cloudy", 0.3), ("Mostly Cloudy", 0.7),
            ("Cloudy", 0.9), ("Overcast", 0.95), ("Rain", 0.95), ("Thunderstorms", 0.95),
            ("Snow", 0.95), ("Foggy", 0),
        ]
        for (condition, want) in cases {
            XCTAssertEqual(SkyCover.from(condition: condition, percent: nil).fraction, want, condition)
        }
    }

    func testFogComesFromTheCondition() {
        XCTAssertTrue(SkyCover.from(condition: "Foggy", percent: 60).fog)
        XCTAssertTrue(SkyCover.from(condition: "Haze", percent: nil).fog)
        XCTAssertTrue(SkyCover.from(condition: "Mist", percent: 10).fog)
        XCTAssertFalse(SkyCover.from(condition: "Mostly Cloudy", percent: 70).fog)
    }
}
