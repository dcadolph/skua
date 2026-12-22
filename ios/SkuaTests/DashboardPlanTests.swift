import CoreGraphics
import XCTest

@testable import Skua

final class DashboardPlanTests: XCTestCase {
    // Card is a test card: its size and how tall it measures.
    private struct Card {
        // size is what the card tells the plan.
        var size: CardSize
        // height is the card's natural height.
        var height: CGFloat
        // steps lists the heights a trailing card can shrink to, tallest first,
        // the last being its least height.
        var steps: [CGFloat] = []
    }

    // plan is the plan under test, with its default rules.
    private let plan = DashboardPlan()

    // width3 is a width that holds three columns of 400 points.
    private let width3: CGFloat = 1236

    // frames plans cards at width. A trailing card given a height reports the
    // tallest step that fits, or its least height when none does, the way a
    // view that fits its content behaves.
    private func frames(_ cards: [Card], width: CGFloat) -> [CGRect] {
        plan.frames(cards.map(\.size), width: width) { i, _, height in
            let card = cards[i]
            guard let height, !card.steps.isEmpty else { return card.height }
            return card.steps.first { $0 <= height + 0.5 } ?? card.steps.last!
        }
    }

    // wildlife is a trailing card 1600 points tall that can drop to 700.
    private var wildlife: Card {
        Card(size: .of("wildlife"), height: 1600, steps: [1600, 1300, 1000, 700])
    }

    // testTrailingTakesLastColumnAtWeatherHeight checks the trailing card runs
    // down the last column, cut to the height the weather columns set, and
    // the weather cards fill the leading columns.
    func testTrailingTakesLastColumnAtWeatherHeight() {
        let cards = [
            Card(size: .of("flight"), height: 800),
            Card(size: .of("gauges"), height: 500),
            Card(size: .of("air"), height: 282),
            wildlife,
        ]
        let f = frames(cards, width: width3)
        let last = width3 - 400
        XCTAssertEqual(f[3].minX, last, accuracy: 1)
        XCTAssertEqual(f[3].minY, 0, accuracy: 1)
        for i in 0..<3 {
            XCTAssertLessThan(f[i].minX, last - 1, "weather card \(i) sits in a leading column")
        }
        XCTAssertEqual(f[3].maxY, 800, accuracy: 1)
        XCTAssertEqual(f[0].maxY, 800, accuracy: 1)
        XCTAssertEqual(f[2].maxY, 800, accuracy: 1)
    }

    // testTrailingTooTallGrowsWeather checks the weather columns grow to the
    // trailing card's least height when it cannot fit in theirs.
    func testTrailingTooTallGrowsWeather() {
        let cards = [Card(size: .of("gauges"), height: 300), Card(size: .of("air"), height: 200), wildlife]
        let f = frames(cards, width: width3)
        XCTAssertEqual(f[2].height, 700, accuracy: 1)
        XCTAssertEqual(f[0].maxY, 700, accuracy: 1)
        XCTAssertEqual(f[1].maxY, 700, accuracy: 1)
    }

    // testShortTrailingHeadsLastColumn checks a trailing card shorter than
    // the weather heads the last column at its own height, with weather under it.
    func testShortTrailingHeadsLastColumn() {
        var short = wildlife
        short.height = 300
        short.steps = [300]
        let cards = [
            Card(size: .of("gauges"), height: 400),
            Card(size: .of("air"), height: 400),
            Card(size: .of("uv"), height: 400),
            Card(size: .of("air"), height: 400),
            short,
        ]
        let f = frames(cards, width: width3)
        let last = width3 - 400
        XCTAssertEqual(f[4].minX, last, accuracy: 1)
        XCTAssertEqual(f[4].minY, 0, accuracy: 1)
        XCTAssertTrue(f[0..<4].contains { abs($0.minX - last) < 1 && $0.minY > f[4].minY })
        let foot = f.map(\.maxY).max() ?? 0
        XCTAssertTrue(f.filter { abs($0.minX - last) < 1 }.contains { abs($0.maxY - foot) < 1 })
    }

    // testFoldedTrailingFlowsAsBar checks a folded trailing card sits on the
    // shelf and the weather takes every column.
    func testFoldedTrailingFlowsAsBar() {
        let cards = [
            Card(size: .of("gauges"), height: 300),
            Card(size: .of("air"), height: 300),
            Card(size: .of("tides"), height: 300),
            Card(size: .bar, height: 44),
        ]
        let f = frames(cards, width: width3)
        XCTAssertEqual(Set(f[0..<3].map { Int($0.minX) }).count, 3)
        XCTAssertGreaterThanOrEqual(f[3].minY, 300)
        XCTAssertEqual(f[3].height, 44, accuracy: 1)
    }

    // testLoneTrailingIsNotPinned checks a trailing card alone keeps its full
    // height and is not pushed to the last column.
    func testLoneTrailingIsNotPinned() {
        let f = frames([wildlife], width: width3)
        XCTAssertEqual(f[0].minX, 0, accuracy: 1)
        XCTAssertEqual(f[0].height, 1600, accuracy: 1)
    }

    // testOneColumnStacksTrailingLast checks a narrow page stacks the cards
    // with the trailing card last at its full height.
    func testOneColumnStacksTrailingLast() {
        let cards = [Card(size: .of("flight"), height: 500), wildlife]
        let f = frames(cards, width: 360)
        XCTAssertEqual(f[1].minY, 518, accuracy: 1)
        XCTAssertEqual(f[1].height, 1600, accuracy: 1)
    }

    // testFirmCardGetsNoBlankFoot checks the flight plan is not left alone in
    // a short column when another deal levels the columns, and that cards of
    // one group keep their order down the page.
    func testFirmCardGetsNoBlankFoot() {
        let cards = [
            Card(size: .of("flight", group: 1), height: 520),
            Card(size: .of("gauges", group: 2), height: 235),
            Card(size: .of("air", group: 2), height: 180),
            Card(size: .of("tides", group: 3), height: 330),
            wildlife,
        ]
        let f = frames(cards, width: width3)
        XCTAssertEqual(f[0].height, 520, accuracy: 1)
        XCTAssertLessThanOrEqual(f[1].minY, f[2].minY)
        let weatherFoot = f[0..<4].map(\.maxY).max() ?? 0
        XCTAssertEqual(f[4].maxY, weatherFoot, accuracy: 1)
    }

    // testWideCardsNarrowToLevel checks wide cards that would leave a short
    // column beside them take one column each when that levels the page.
    func testWideCardsNarrowToLevel() {
        let cards = [
            Card(size: .of("gauges"), height: 330),
            Card(size: .of("graph"), height: 300),
            Card(size: .of("graph"), height: 300),
        ]
        let f = frames(cards, width: width3)
        XCTAssertTrue(f.allSatisfy { abs($0.width - 400) < 1 })
        XCTAssertEqual(Set(f.map { Int($0.maxY) }).count, 1)
    }
}

final class HourStepTests: XCTestCase {
    // Test 0: A wide strip shows every hour.
    func testWideShowsEveryHour() {
        XCTAssertEqual(HourColumn.step(width: 1256, count: 24), 1)
    }

    // Test 1: A 520 point dashboard skips enough hours that each name has room.
    func testNarrowSpacesHoursOut() {
        let step = HourColumn.step(width: 472, count: 24)
        XCTAssertEqual(step, 3)
        XCTAssertGreaterThanOrEqual(472 / CGFloat((24 + step - 1) / step + 1), HourColumn.minWidth)
    }

    // Test 2: Every width gives columns at least minWidth wide when it can.
    func testColumnsNeverTooNarrow() {
        for width in stride(from: CGFloat(200), through: 2000, by: 7) {
            let step = HourColumn.step(width: width, count: 24)
            let columns = (24 + step - 1) / step + 1
            if step < 24 {
                XCTAssertGreaterThanOrEqual(width / CGFloat(columns), HourColumn.minWidth, "width \(width)")
            }
        }
    }

    // Test 3: No hours or no width falls back to every hour.
    func testEmpty() {
        XCTAssertEqual(HourColumn.step(width: 500, count: 0), 1)
        XCTAssertEqual(HourColumn.step(width: 0, count: 24), 1)
    }
}
