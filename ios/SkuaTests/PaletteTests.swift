import SwiftUI
import XCTest

@testable import Skua

// PaletteTests holds every palette to the readability rules: text 4.5:1 on the
// background and surfaces, the accent 3:1 as large text and glyphs, and every
// data color 3:1 on every background it sits on. A failure means the palette
// needs fixing, never the data color.
final class PaletteTests: XCTestCase {

    // backgrounds are the palette colors text and data sit on.
    private func backgrounds(_ p: Palette) -> [(String, Color)] {
        [("ground", p.ground), ("sky", p.sky), ("surface", p.surface), ("elevated", p.elevated)]
    }

    // dataColors are the fixed colors that carry meaning: the data hues, the
    // cold-to-hot temperature scale, and the UV and air quality categories.
    private var dataColors: [(String, Color)] {
        let hues: [(String, Color)] = [
            ("warn", Theme.warn), ("rain", Theme.rain), ("blue", Theme.blue),
            ("cyan", Theme.cyan), ("teal", Theme.teal), ("green", Theme.green),
            ("yellow", Theme.yellow), ("amber", Theme.amber), ("purple", Theme.purple),
            ("violet", Theme.violet), ("slate", Theme.slate),
        ]
        var out = hues
        out += stride(from: -20.0, through: 45, by: 1).map { ("temperature \(Int($0))C", tempColor($0)) }
        out += (0...12).map { ("UV \($0)", MetricReader.uvColor(Double($0))) }
        out += stride(from: 0, through: 400, by: 10).map { ("AQI \($0)", airColor($0)) }
        return out
    }

    func testPalettesHaveUniqueIDs() {
        let ids = Palette.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Palette.named("nope").id, "storm")
    }

    func testEveryPaletteCanBePickedForAWidget() {
        let picks = PaletteChoice.allCases.filter { $0 != .match }.map(\.rawValue)
        XCTAssertEqual(picks, Palette.all.map(\.id))
        XCTAssertEqual(PaletteChoice.dusk.palette.id, "dusk")
        XCTAssertEqual(PaletteChoice.match.palette.id, Theme.active.id)
    }

    func testTextIsReadable() {
        for p in Palette.all {
            for (bg, color) in backgrounds(p) {
                for (name, fg, need) in [("text", p.text, 4.5), ("muted", p.muted, 4.5), ("accent", p.accent, 3.0)] {
                    let ratio = contrast(fg, color)
                    XCTAssertGreaterThanOrEqual(ratio, need, "\(p.name) \(name) on \(bg) is \(String(format: "%.2f", ratio)):1")
                }
            }
        }
    }

    func testDataColorsAreReadable() {
        for p in Palette.all {
            for (bg, color) in backgrounds(p) {
                for (name, fg) in dataColors {
                    let ratio = contrast(fg, color)
                    XCTAssertGreaterThanOrEqual(ratio, 3.0, "\(p.name) \(name) on \(bg) is \(String(format: "%.2f", ratio)):1")
                }
            }
        }
    }

    // testLightPageIsReadable checks a light palette's page: its own text 4.5:1
    // and the accent 3:1 on the page, besides the tiles the other tests cover.
    func testLightPageIsReadable() {
        let light = Palette.all.filter { $0.light != nil }
        XCTAssertFalse(light.isEmpty)
        for p in light {
            guard let page = p.light else { continue }
            for (name, fg, need) in [("text", page.text, 4.5), ("muted", page.muted, 4.5), ("accent", p.accent, 3.0)] {
                let ratio = contrast(fg, page.background)
                XCTAssertGreaterThanOrEqual(ratio, need, "\(p.name) page \(name) is \(String(format: "%.2f", ratio)):1")
            }
        }
    }

    // testSkyHoldsWhiteText checks the white text over the live sky, which is
    // the page on a dark palette and the band on a light one, at every scene.
    func testSkyHoldsWhiteText() {
        let scenes: [SkyScene] = [.clearDay, .clearNight, .cloudyDay, .cloudyNight, .rain, .storm, .snow]
        for scene in scenes {
            for c in scene.colors {
                XCTAssertGreaterThanOrEqual(contrast(.white, c), 4.5, "white on the \(scene) sky")
            }
        }
    }

    // testHazardousStaysDarkerAndRedder checks that the Hazardous maroon still
    // reads as its own step past Very Unhealthy purple: darker, and red where
    // the purple is blue.
    func testHazardousStaysDarkerAndRedder() {
        let hazardous = airColor(350)
        let veryUnhealthy = airColor(250)
        XCTAssertLessThan(luminance(hazardous), luminance(veryUnhealthy) * 0.9)
        let h = resolved(hazardous)
        let v = resolved(veryUnhealthy)
        XCTAssertGreaterThan(h.red - h.blue, 0.3)
        XCTAssertLessThan(v.red - v.blue, 0)
    }

    // testOneUVScale checks that the app has one UV color scale. It reads the
    // sources: every function that maps UV to a color must be the shared
    // MetricReader.uvColor, and no UV line may set its own color, so a view
    // that draws UV can only take its color from the scale the contrast test
    // checks.
    func testOneUVScale() throws {
        let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let scaleDef = try NSRegularExpression(pattern: #"func\s+\w*[uU][vV]\w*\s*\([^)]*\)\s*->\s*Color\b"#)
        let ownColor = try NSRegularExpression(pattern: #"(?i)\buv\w*\b.*Color\(red:|Color\(red:.*\buv\w*\b"#)
        var defs: [String] = []
        let files = FileManager.default.enumerator(at: ios, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift", !url.path.contains("Tests/") else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for (n, line) in text.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                if scaleDef.firstMatch(in: line, range: range) != nil {
                    defs.append("\(url.lastPathComponent):\(n + 1)")
                }
                XCTAssertNil(ownColor.firstMatch(in: line, range: range),
                             "\(url.lastPathComponent):\(n + 1) colors UV by hand: \(line)")
            }
        }
        XCTAssertEqual(defs.count, 1, "UV color scales: \(defs)")
        XCTAssertTrue(defs.first?.hasPrefix("WatchMetrics.swift:") ?? false, "UV color scales: \(defs)")
    }

    // contrast is the WCAG contrast ratio between two opaque colors.
    private func contrast(_ a: Color, _ b: Color) -> Double {
        let la = luminance(a)
        let lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // luminance is a color's WCAG relative luminance, resolved for a dark
    // interface so system colors take their dark variants.
    private func luminance(_ c: Color) -> Double {
        let r = resolved(c)
        return 0.2126 * Double(r.linearRed) + 0.7152 * Double(r.linearGreen) + 0.0722 * Double(r.linearBlue)
    }

    // resolved is a color's components for a dark interface, so system colors
    // take their dark variants.
    private func resolved(_ c: Color) -> Color.Resolved {
        var env = EnvironmentValues()
        env.colorScheme = .dark
        return c.resolve(in: env)
    }
}
