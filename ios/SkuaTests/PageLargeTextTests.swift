import SwiftUI
import XCTest

@testable import Skua

// PageLargeTextTests covers how the forecast page's cards follow the text size.
final class PageLargeTextTests: XCTestCase {
    // sizes is every text size below the accessibility ones.
    private let sizes = DynamicTypeSize.allCases.filter { !$0.isAccessibilitySize }

    // width measures words set in a text style at a text size.
    private func width(_ s: String, _ style: UIFont.TextStyle, bold: Bool, at size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let points = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        let font = UIFont.systemFont(ofSize: points, weight: bold ? .semibold : .regular)
        return (s as NSString).size(withAttributes: [.font: font]).width
    }

    // testStatColumns checks three stats a line become two and then one, and two
    // stay two until the accessibility sizes.
    func testStatColumns() {
        for size in DynamicTypeSize.allCases {
            let want = size.isAccessibilitySize ? (1, 1) : size > .large ? (2, 2) : (3, 2)
            XCTAssertEqual(statColumns(3, at: size), want.0, "three at \(size)")
            XCTAssertEqual(statColumns(2, at: size), want.1, "two at \(size)")
        }
    }

    // testTabBarFits checks the tab bar fits a 320 point wide screen at every
    // text size, never shrinks as the text grows, and stops at xxxLarge.
    @MainActor
    func testTabBarFits() {
        var heights: [DynamicTypeSize: CGFloat] = [:]
        for width in [320.0, 375, 430] {
            var last: CGFloat = 0
            for size in DynamicTypeSize.allCases {
                let host = UIHostingController(
                    rootView: TabBar(page: .constant(0), search: {}).dynamicTypeSize(size))
                let got = host.sizeThatFits(in: CGSize(width: width, height: 1000))
                XCTAssertLessThanOrEqual(got.width, width, "\(size) on \(width)")
                XCTAssertGreaterThanOrEqual(got.height, last, "\(size) on \(width)")
                last = got.height
                heights[size] = got.height
            }
            XCTAssertEqual(heights[.accessibility5], heights[.xxxLarge], "on \(width)")
            XCTAssertEqual(heights[.large], 64, "on \(width)")
        }
    }

    // testDayColumnsHoldTheirWidestValue checks no column of the 7-day card is
    // narrower than the widest thing it can hold.
    func testDayColumnsHoldTheirWidestValue() {
        let days = Calendar.current.shortWeekdaySymbols
        let held: [(DayColumn, [String], UIFont.TextStyle, Bool)] = [
            (.day, days, .subheadline, true), (.chance, ["100%"], .caption1, false),
            (.low, ["-12°", "104°"], .subheadline, true), (.high, ["-12°", "104°"], .subheadline, true),
        ]
        for size in sizes {
            for (column, words, style, bold) in held {
                let have = column.width(at: size)
                // A low may run a little into the 10 point gap before it.
                let spill: CGFloat = column == .low ? 3 : 0
                for word in words {
                    let need = width(word, style, bold: bold, at: size)
                    XCTAssertGreaterThanOrEqual(have + spill, need, "\(word) in \(column) at \(size)")
                }
            }
        }
    }

    // testHotLowKeepsOneLine checks a low of 104° leaves the 7-day card as tall
    // as a mild one, in both styles.
    @MainActor
    func testHotLowKeepsOneLine() {
        let keepUnits = UserDefaults.standard.object(forKey: "skua.imperial")
        UserDefaults.standard.set(true, forKey: "skua.imperial")
        defer { UserDefaults.standard.set(keepUnits, forKey: "skua.imperial") }
        func height(_ low: Double, _ style: String, _ size: DynamicTypeSize) -> CGFloat {
            let day = DailyPoint(
                date: Date(), sunrise: Date(), sunset: Date(), condition: "Clear", highC: 43, lowC: (low - 32) / 1.8,
                apparentHighC: nil, apparentLowC: nil, uvIndexMax: 8, precipSumMM: nil, windMaxKph: nil,
                windGustMaxKph: nil, daylightSec: nil, precipProb: 100)
            return UIHostingController(rootView: DailyCard(days: [day], style: style).dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: 343, height: 2000)).height
        }
        for size in sizes {
            for style in ["bars", "compact"] {
                XCTAssertEqual(height(104, style, size), height(70, style, size), "\(style) at \(size)")
            }
        }
    }

    // testDayColumnsTooWideTakeTheLargeRow checks a day takes the two line large
    // row where its columns and gaps pass the 260 points inside the card on a 320
    // point screen, in both styles, so the row is taller there than on a wide one.
    @MainActor
    func testDayColumnsTooWideTakeTheLargeRow() {
        let day = DailyPoint(
            date: Date(), sunrise: Date(), sunset: Date(), condition: "Thunderstorms", highC: 30, lowC: 20,
            apparentHighC: nil, apparentLowC: nil, uvIndexMax: 8, precipSumMM: nil, windMaxKph: nil,
            windGustMaxKph: nil, daylightSec: nil, precipProb: 100)
        // gaps is the least space between the columns: four of 4 points under
        // bars, and five of 10 around the compact row's spacer.
        let styles: [(String, CGFloat)] = [("bars", 16), ("compact", 50)]
        for (style, gaps) in styles {
            var tooWide: [DynamicTypeSize] = []
            for size in sizes {
                let need = DayColumn.allCases.map { $0.width(at: size) }.reduce(0, +) + gaps
                guard need > 260 else { continue }
                tooWide.append(size)
                let card = UIHostingController(rootView: DailyCard(days: [day], style: style).dynamicTypeSize(size))
                let narrow = card.sizeThatFits(in: CGSize(width: 288, height: 2000)).height
                let wide = card.sizeThatFits(in: CGSize(width: 398, height: 2000)).height
                XCTAssertGreaterThan(narrow, wide + 1, "\(style) at \(size)")
            }
            // The bars columns just fit, and the compact ones, with wider gaps, do not.
            XCTAssertEqual(tooWide.contains(.xxxLarge), style == "compact", style)
        }
    }

    // testTideTimesKeepTheirShare checks four tides break into two lines where
    // the row holds all their times but an equal share cuts the widest one.
    @MainActor
    func testTideTimesKeepTheirShare() throws {
        let keepZone = PlaceClock.zone
        defer { PlaceClock.zone = keepZone }
        // The place's clock reads 23:30, so every tide is today and past, and the
        // card has no next tide whose words could wrap.
        let now = Int(Date().timeIntervalSince1970)
        let ahead = (23 * 3600 + 30 * 60 - now % 86_400 + 86_400) % 86_400
        PlaceClock.zone = try XCTUnwrap(TimeZone(secondsFromGMT: ahead > 43_200 ? ahead - 86_400 : ahead))
        let midnight = PlaceClock.calendar.startOfDay(for: Date())
        let events = [(4, 12), (10, 45), (16, 41), (22, 58)].enumerated().map { i, at in
            TideEvent(
                time: midnight.addingTimeInterval(TimeInterval(at.0 * 3600 + at.1 * 60)),
                type: i % 2 == 0 ? "low" : "high", heightFt: 4.2)
        }
        func height(_ count: Int, _ width: CGFloat, _ size: DynamicTypeSize) -> CGFloat {
            let tides = Tides(
                available: true, stationId: "1", stationName: "Pier", state: "", distanceKm: 2, datum: "MLLW",
                units: "ft", events: Array(events.prefix(count)))
            return UIHostingController(rootView: TideCard(tides: tides).dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: width, height: 2000)).height
        }

        let points = grownSize(12.5, relativeTo: .footnote, at: .xxxLarge)
        let font = UIFont.systemFont(ofSize: points, weight: .semibold)
        let times = events.map { ($0.time.placeTime as NSString).size(withAttributes: [.font: font]).width }
        let widest = try XCTUnwrap(times.max())
        // The card is 28 points wider than its row, which has three 6 point gaps.
        let edges: CGFloat = 28 + 18
        let words = times.reduce(0, +) + edges
        let shares = widest * 4 + edges
        XCTAssertGreaterThan(shares, words + 8)
        let between = (words + shares) / 2
        XCTAssertGreaterThan(height(4, between, .xxxLarge), height(2, between, .xxxLarge) + 1)
        // With room for four of the widest, and at the default size, it is one line.
        XCTAssertEqual(height(4, shares + 8, .xxxLarge), height(2, shares + 8, .xxxLarge), accuracy: 1)
        XCTAssertEqual(height(4, 343, .large), height(2, 343, .large), accuracy: 1)
    }

    // testPlaceTitle checks the name stays at 30 points up to the default size,
    // grows no more than 1.3 times, and never breaks a word that fits at 30.
    @MainActor
    func testPlaceTitle() {
        for size in DynamicTypeSize.allCases {
            for name in ["Austin", "Fredericksburg", "San Luis Obispo", ""] {
                let got = PlaceTitle.size(name, room: 190, at: size)
                if size <= .large { XCTAssertEqual(got, 30, "\(name) at \(size)") }
                XCTAssertGreaterThanOrEqual(got, 30, "\(name) at \(size)")
                XCTAssertLessThanOrEqual(got, 39, "\(name) at \(size)")
            }
        }
        XCTAssertEqual(PlaceTitle.size("Austin", room: 260, at: .accessibility5), 39)
        let long = PlaceTitle.size("Fredericksburg", room: 230, at: .accessibility5)
        XCTAssertGreaterThan(long, 30)
        let word = UIHostingController(
            rootView: Text("Fredericksburg").font(.system(size: long, weight: .semibold, design: .serif)).fixedSize())
        XCTAssertLessThanOrEqual(word.sizeThatFits(in: CGSize(width: 5000, height: 5000)).width, 230)
    }

    // testRadarRowFits checks the radar's play row and its labels fit a 320 point
    // screen, whose controls are 256 wide inside, at the biggest size they reach.
    @MainActor
    func testRadarRowFits() {
        let keepZone = PlaceClock.zone
        PlaceClock.zone = TimeZone(secondsFromGMT: 0) ?? .current
        defer { PlaceClock.zone = keepZone }
        let late = RadarFrame(time: Date(timeIntervalSince1970: 22 * 3600 + 50 * 60), path: "", future: true)
        var last: CGFloat = 0
        for size in sizes {
            let row = UIHostingController(
                rootView: RadarPlayRow(shown: late, playing: .constant(true)).fixedSize().dynamicTypeSize(size))
            let got = row.sizeThatFits(in: CGSize(width: 5000, height: 1000)).width
            XCTAssertLessThanOrEqual(got, 256, "\(size)")
            XCTAssertGreaterThanOrEqual(got, last, "\(size)")
            last = got
        }
    }
}
