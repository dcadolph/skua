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
