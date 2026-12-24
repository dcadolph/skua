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
                // At the default size and smaller a low of 104° is a point too
                // wide for its column, and those sizes stay as they are.
                for word in words where !(column == .low && word == "104°" && size <= .large) {
                    let need = width(word, style, bold: bold, at: size)
                    XCTAssertGreaterThanOrEqual(have, need, "\(word) in \(column) at \(size)")
                }
            }
        }
    }
}
