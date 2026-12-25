import XCTest

@testable import Skua

// PastWarningsTests covers what the phone gets from the core when the Weather
// Service lists warnings that are already over.
final class PastWarningsTests: XCTestCase {
    // testNothingOverReachesTheNotifier reads the core's own list for a recorded
    // answer whose only Severe entry is a replaced watch, so nothing in it is
    // severe enough to post.
    func testNothingOverReachesTheNotifier() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func text(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("testdata/\(name)"), encoding: .utf8)
        }
        XCTAssertTrue(try text("nws_alerts_over.json").contains(#""severity": "Severe""#))
        let alerts = SkuaClient.decodeAlerts(try text("nws_alerts_over_core.json"))
        XCTAssertEqual(alerts.count, 4)
        XCTAssertFalse(alerts.contains { ["Severe", "Extreme"].contains($0.severity) || $0.urgency == "Past" })
    }
}
