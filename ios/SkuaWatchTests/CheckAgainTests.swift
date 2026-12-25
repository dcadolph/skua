import XCTest

@testable import SkuaWatch

// CheckAgainTests covers the button that checks again: its state while a check
// runs, that it passes the limit, what VoiceOver reads, and its tap area.
@MainActor
final class CheckAgainTests: XCTestCase {
    // testOneAtATime checks the button runs until the check is done, and that
    // a second tap meanwhile starts nothing.
    func testOneAtATime() async {
        var count = 0
        var finish: CheckedContinuation<Void, Never>?
        let again = CheckAgain { _, _ in
            count += 1
            await withCheckedContinuation { finish = $0 }
        }
        XCTAssertFalse(again.running)
        let first = Task { await again.tap() }
        while finish == nil { await Task.yield() }
        XCTAssertTrue(again.running)
        await again.tap()
        XCTAssertEqual(count, 1)
        XCTAssertTrue(again.running, "the second tap does not end the first check")
        finish?.resume()
        finish = nil
        await first.value
        XCTAssertFalse(again.running)
        let next = Task { await again.tap() }
        while finish == nil { await Task.yield() }
        XCTAssertEqual(count, 2)
        finish?.resume()
        await next.value
    }

    // testPassesTheLimit checks each tap asks for the forecast by force and
    // for the warnings, within the five minutes.
    func testPassesTheLimit() async {
        var asks = 0
        var forced: [Bool] = []
        let desk = WatchWarnings(file: nil) { _, _ in
            await MainActor.run { asks += 1 }
            return []
        }
        desk.check(lat: 30.27, lon: -97.74)
        await desk.asking?.value
        XCTAssertEqual(asks, 1)
        let again = CheckAgain { force, byHand in
            forced.append(force)
            desk.check(lat: 30.27, lon: -97.74, byHand: byHand)
            await desk.asking?.value
        }
        await again.tap()
        await again.tap()
        XCTAssertEqual(asks, 3)
        XCTAssertEqual(forced, [true, true])
    }

    // testSpoken checks what VoiceOver reads for each state of the foot.
    func testSpoken() {
        let fc = Scenarios.forecast(.init(), observed: Date())
        let time = fc.current.time
        let at = time.placeTime
        func spoken(unchecked: Bool, aged: Bool, after: TimeInterval = 0) -> String {
            CheckLine.spoken(fc, unchecked: unchecked, aged: aged, now: time.addingTimeInterval(after))
        }
        XCTAssertEqual(spoken(unchecked: false, aged: true), "As of \(at). Check again.")
        XCTAssertEqual(spoken(unchecked: false, aged: true, after: 720), "As of \(at), 12m ago. Check again.")
        XCTAssertEqual(spoken(unchecked: true, aged: true), "Couldn't check for warnings. As of \(at). Check again.")
        XCTAssertEqual(spoken(unchecked: true, aged: false), "Couldn't check for warnings. Check again.")
    }

    // testTapArea checks a short line gets 44 points, mostly below it, and a
    // tall one keeps its own height.
    func testTapArea() {
        func area(_ height: CGFloat) -> CGRect {
            TapArea().path(in: CGRect(x: 0, y: 0, width: 100, height: height)).boundingRect
        }
        XCTAssertEqual(area(14), CGRect(x: 0, y: -12, width: 100, height: 44))
        XCTAssertEqual(area(30), CGRect(x: 0, y: 0, width: 100, height: 44))
        XCTAssertEqual(area(60), CGRect(x: 0, y: 0, width: 100, height: 60))
    }
}
