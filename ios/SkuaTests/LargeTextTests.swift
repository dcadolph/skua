import SwiftUI
import XCTest

@testable import Skua

// LargeTextTests covers how Flight Plan's sizes and layout follow the text size.
final class LargeTextTests: XCTestCase {
    // styles are the text styles Flight Plan's sizes follow, with a size for each.
    private let styles: [(size: CGFloat, style: Font.TextStyle)] = [
        (9, .caption), (11.5, .caption), (14, .footnote), (16, .callout), (17, .body), (21, .title3), (96, .caption),
    ]

    // testSizeRule checks a size stands still through the default text size and
    // then grows with every step.
    func testSizeRule() {
        for (size, style) in styles {
            var last = size
            for textSize in DynamicTypeSize.allCases {
                let got = grownSize(size, relativeTo: style, at: textSize)
                if textSize <= .large {
                    XCTAssertEqual(got, size, "\(size) \(style) at \(textSize)")
                } else {
                    XCTAssertGreaterThan(got, last, "\(size) \(style) at \(textSize)")
                }
                last = got
            }
        }
    }

    // testLayoutChoice checks the layout for every text size.
    func testLayoutChoice() {
        for textSize in DynamicTypeSize.allCases {
            let want: FlightLayout = textSize.isAccessibilitySize ? .stacked : textSize > .large ? .rows : .across
            XCTAssertEqual(FlightLayout(textSize), want, "\(textSize)")
        }
        XCTAssertEqual(FlightLayout(.large), .across)
        XCTAssertEqual(FlightLayout(.xLarge), .rows)
        XCTAssertEqual(FlightLayout(.accessibility1), .stacked)
    }
}
