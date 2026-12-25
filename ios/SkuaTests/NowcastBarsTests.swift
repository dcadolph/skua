import SwiftUI
import XCTest

@testable import Skua

// NowcastBarsTests covers what the Nowcast card says and draws.
@MainActor
final class NowcastBarsTests: XCTestCase {
    // start is 3 PM UTC on a fixed day.
    private let start = Date(timeIntervalSince1970: 1_798_210_800)

    // points is a run of 15-minute points from start, one for each depth.
    private func points(_ depths: [Double]) -> [MinutelyPoint] {
        depths.enumerated().map { i, mm in
            MinutelyPoint(time: start.addingTimeInterval(Double(i) * 900), precipMM: mm)
        }
    }

    // testWords checks the reach comes from the points.
    func testWords() {
        let want = [3: "Next 45 min", 4: "Next hour", 6: "Next 90 min", 8: "Next 2 hours"]
        for (count, words) in want {
            XCTAssertEqual(NowcastBars(points: points(Array(repeating: 1, count: count))).words, words)
        }
    }

    // testUnits checks the amounts and their label in both unit systems.
    func testUnits() {
        let rain = points([25.4, 1, 0.02])
        let inches = NowcastBars(points: rain, imperial: true)
        XCTAssertEqual(inches.unit, "in per 15 min")
        XCTAssertEqual(inches.height(rain[0]), 1, accuracy: 0.001)
        XCTAssertEqual(rain.map(inches.spoken), ["1.00 in", "0.04 in", "under 0.01 in"])
        let metric = NowcastBars(points: rain, imperial: false)
        XCTAssertEqual(metric.unit, "mm per 15 min")
        XCTAssertEqual(metric.height(rain[0]), 25.4, accuracy: 0.001)
        XCTAssertEqual(rain.map(metric.spoken), ["25.4 mm", "1.0 mm", "under 0.1 mm"])
    }

    // testBars checks a bar covers its own span, a trickle still shows, a dry
    // point gets nothing, and the scale leaves room above the tallest.
    func testBars() {
        let rain = points([0, 0.01, 4])
        for imperial in [true, false] {
            let bars = NowcastBars(points: rain, imperial: imperial)
            XCTAssertEqual(bars.wet.map(\.time), [rain[1].time, rain[2].time])
            XCTAssertEqual(bars.end(rain[1]).timeIntervalSince(rain[1].time), 630, accuracy: 0.001)
            XCTAssertEqual(bars.times, start...start.addingTimeInterval(2700))
            XCTAssertEqual(bars.height(rain[1]) / bars.scale.upperBound, 0.05, accuracy: 0.0001)
            XCTAssertLessThan(bars.height(rain[2]), bars.scale.upperBound * 0.8)
            // Nothing but a trickle stays low on the scale.
            let light = NowcastBars(points: points([0.05]), imperial: imperial)
            XCTAssertLessThan(light.height(light.points[0]), light.scale.upperBound * 0.1)
        }
    }

    // testTicks checks the labeled times sit on the place's clock and stop
    // before one that would run off the end.
    func testTicks() throws {
        let late = points(Array(repeating: 1, count: 8)).map {
            MinutelyPoint(time: $0.time.addingTimeInterval(420), precipMM: 1)
        }
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let minutes = { (dates: [Date]) in dates.map { Int($0.timeIntervalSince(self.start) / 60) } }
        XCTAssertEqual(minutes(NowcastBars(points: late).ticks(zone: utc)), [30, 60, 90])
        XCTAssertEqual(minutes(NowcastBars(points: Array(late.prefix(4))).ticks(zone: utc)), [15, 30, 45])
        let kathmandu = try XCTUnwrap(TimeZone(identifier: "Asia/Kathmandu"))
        XCTAssertEqual(minutes(NowcastBars(points: late).ticks(zone: kathmandu)), [15, 45, 75])
    }

    // testBarsAreDrawn looks for the rain color in the chart's own part of the
    // picture, below the title and heading, which use the color too.
    func testBarsAreDrawn() throws {
        for depths in [[0, 0.6, 1.8, 2.4, 1.2, 0.4, 0, 0], [1, 2, 1, 1]] {
            let wet = try rainPixels(points(depths))
            XCTAssertGreaterThan(wet, 400, "no bars for \(depths.count) points")
        }
        // A trickle alone still leaves a mark.
        XCTAssertGreaterThan(try rainPixels(points([0, 0.01, 0, 0])), 40)
    }

    // rainPixels counts the pixels near the rain color in the bottom 80 points
    // of the card, which hold the chart.
    private func rainPixels(_ points: [MinutelyPoint]) throws -> Int {
        let width = 343.0
        let host = UIHostingController(rootView: NowcastCard(minutely: points)
            .frame(width: width).background(Color.black).environment(\.colorScheme, .dark).ignoresSafeArea())
        let size = host.sizeThatFits(in: CGSize(width: width, height: 1000))
        let frame = CGRect(origin: .zero, size: CGSize(width: width, height: size.height))
        let window = UIWindow(frame: frame)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = frame
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let w = Int(width), h = Int(size.height.rounded(.down))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { _ in
            host.view.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: w, height: h))
        // The section pads its content by 14 points at the bottom.
        var count = 0
        for y in max(0, h - 94)..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let red = Int(bytes[i]), green = Int(bytes[i + 1]), blue = Int(bytes[i + 2])
                if blue > 180, green > 110, green < 190, red < 110 { count += 1 }
            }
        }
        return count
    }
}
