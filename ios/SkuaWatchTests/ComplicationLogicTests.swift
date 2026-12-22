import SwiftUI
import WidgetKit
import XCTest

@testable import SkuaWatch

// ComplicationLogicTests checks what every complication reads across the
// scenarios: readings and gauges stay in range and print no broken numbers,
// timelines and reloads follow the rain, and saved designs resolve the way
// the face expects when they change on the phone.
final class ComplicationLogicTests: XCTestCase {
    private let now = Scenarios.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // broken reports text that prints a number that went wrong.
    private func broken(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(nan|inf|infinity)\b"#, options: .regularExpression) != nil
            || text.contains("-0°") || text.contains("−0°")
    }

    // zoned sets the place clock to a scenario's zone.
    private func zoned(_ s: Scenario) {
        PlaceClock.zone = s.stored.flatMap { TimeZone(identifier: $0.zone) } ?? TimeZone(identifier: "UTC")!
    }

    // testReadingsStaySane reads every metric in every scenario and unit and
    // checks the text and gauges.
    func testReadingsStaySane() {
        for s in Scenarios.all {
            guard let fc = s.fc else { continue }
            zoned(s)
            for imperial in [true, false] {
                for m in WeatherMetric.allCases {
                    let ctx = "\(s.name) \(m) \(imperial ? "imperial" : "metric")"
                    guard let r = MetricReader.read(m, fc, at: s.date, imperial: imperial) else { continue }
                    XCTAssertFalse(r.value.isEmpty, "\(ctx): empty value")
                    XCTAssertFalse(r.inline.isEmpty, "\(ctx): empty inline")
                    for text in [r.value, r.short, r.inline, r.corner, r.detail ?? "", r.unit ?? "", r.label] {
                        XCTAssertFalse(broken(text), "\(ctx): \(text)")
                    }
                    if let g = r.gauge {
                        XCTAssertTrue(g.fraction.isFinite && (0...1).contains(g.fraction), "\(ctx): fraction \(g.fraction)")
                    }
                }
            }
        }
    }

    // testSeriesStaySane checks each chart series: finite values in time
    // order, starting at the entry and reaching no further than the chart.
    func testSeriesStaySane() {
        for s in Scenarios.all {
            guard let fc = s.fc else { continue }
            zoned(s)
            for m in WeatherMetric.allCases {
                guard let pts = MetricReader.series(m, fc, from: s.date, imperial: s.imperial) else { continue }
                let ctx = "\(s.name) \(m)"
                XCTAssertFalse(pts.isEmpty, "\(ctx): empty series")
                XCTAssertTrue(pts.allSatisfy { $0.value.isFinite }, "\(ctx): value not finite")
                XCTAssertEqual(pts.map(\.time), pts.map(\.time).sorted(), "\(ctx): out of order")
                if let range = m.chartRange {
                    // The chart's top stretches to the highest value, so
                    // only the floor is fixed.
                    XCTAssertTrue(pts.allSatisfy { $0.value >= range.lowerBound }, "\(ctx): under \(range)")
                }
                if let last = pts.last {
                    XCTAssertLessThanOrEqual(last.time, s.date.addingTimeInterval(13 * 3600), "\(ctx): reaches too far")
                }
            }
        }
    }

    // testGaugesStaySane checks the design gauges for every ranged metric.
    func testGaugesStaySane() {
        for s in Scenarios.all {
            guard let fc = s.fc else { continue }
            zoned(s)
            for m in WeatherMetric.allCases {
                guard let g = GaugeReader.read(m, fc, at: s.date, imperial: s.imperial) else { continue }
                let ctx = "\(s.name) \(m)"
                if let f = g.fraction {
                    XCTAssertTrue(f.isFinite && (0...1).contains(f), "\(ctx): fraction \(f)")
                } else {
                    XCTAssertTrue(g.low.isEmpty && g.high.isEmpty, "\(ctx): ends printed without a scale")
                }
                for text in [g.value, g.low, g.high, g.tag] {
                    XCTAssertFalse(broken(text), "\(ctx): \(text)")
                }
            }
        }
    }

    // testRingChoicesReadOnAnOrdinaryDay checks that every metric a ring slot
    // offers draws a gauge on an ordinary day, so no picked ring is empty.
    func testRingChoicesReadOnAnOrdinaryDay() {
        var w = Scenarios.Weather()
        w.minutes = Scenarios.minutes(from: now, wet: 0..<0)
        w.air = AirQuality(time: now, category: "Good", usAqi: 30, pm25: 5, pm10: 9, ozone: 40, no2: 3, uvIndex: 3)
        let fc = Scenarios.make("mild", w).fc!
        for m in WeatherMetric.ringChoices {
            XCTAssertNotNil(GaugeReader.read(m, fc, at: now, imperial: true), "\(m) draws no gauge")
        }
        for m in WeatherMetric.valueChoices {
            XCTAssertNotNil(MetricReader.read(m, fc, at: now, imperial: true), "\(m) reads nothing")
        }
    }

    // testTemperaturesInBothUnits pins the extremes the slots must fit.
    func testTemperaturesInBothUnits() {
        let all = Dictionary(uniqueKeysWithValues: Scenarios.all.map { ($0.name, $0) })
        XCTAssertEqual(MetricReader.read(.temperature, all["heat-f"]!.fc!, at: now, imperial: true)?.value, "117°")
        XCTAssertEqual(MetricReader.read(.feelsLike, all["heat-f"]!.fc!, at: now, imperial: true)?.value, "126°")
        XCTAssertEqual(MetricReader.read(.temperature, all["cold-f"]!.fc!, at: now, imperial: true)?.value, "-40°")
        XCTAssertEqual(MetricReader.read(.temperature, all["snow-c"]!.fc!, at: now, imperial: false)?.value, "-12°")
    }

    // testWetScenariosReadWet checks that the rain values agree with the
    // nowcast: wet scenarios never read dry, and the dry one never reads wet.
    func testWetScenariosReadWet() {
        let all = Dictionary(uniqueKeysWithValues: Scenarios.all.map { ($0.name, $0) })
        for name in ["rain-now", "rain-soon", "snow-c"] {
            let fc = all[name]!.fc!
            XCTAssertNotNil(Nowcast.wetWindow(fc, now: now), "\(name): no wet window")
            let r = MetricReader.read(.rainNextHour, fc, at: now, imperial: true)
            XCTAssertNotNil(r, name)
            for text in [r?.value ?? "", r?.inline ?? "", r?.detail ?? ""] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains("dry"), "\(name): \(text)")
            }
        }
        let dry = MetricReader.read(.rainNextHour, all["mild-f"]!.fc!, at: now, imperial: true)
        for text in [dry?.value ?? "", dry?.inline ?? ""] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("rain in"), "mild: \(text)")
        }
    }

    // testTimelineDates checks the entry times: now first, then the hours,
    // and the five-minute steps through the first hour when asked.
    func testTimelineDates() {
        for start in [now, now.addingTimeInterval(17 * 60 + 23)] {
            let plain = SkuaTimeline.dates(now: start, fiveMinute: false)
            XCTAssertEqual(plain.first, start)
            XCTAssertEqual(plain, plain.sorted())
            XCTAssertEqual(Set(plain).count, plain.count)
            XCTAssertEqual(plain.count, 13)
            XCTAssertTrue(plain.dropFirst().allSatisfy { $0 > start && $0 <= start.addingTimeInterval(12 * 3600) })
            let five = SkuaTimeline.dates(now: start, fiveMinute: true)
            for i in 1...12 {
                XCTAssertTrue(five.contains(start.addingTimeInterval(Double(i) * 300)), "missing \(i * 5) min")
            }
            XCTAssertEqual(five, five.sorted())
            XCTAssertEqual(Set(five).count, five.count)
        }
    }

    // testReloadFollowsRain checks that the timeline reloads sooner with rain
    // in the hour.
    func testReloadFollowsRain() {
        let all = Dictionary(uniqueKeysWithValues: Scenarios.all.map { ($0.name, $0) })
        XCTAssertEqual(SkuaTimeline.policy(all["rain-now"]!.stored, now: now), .after(now.addingTimeInterval(15 * 60)))
        XCTAssertEqual(SkuaTimeline.policy(all["rain-soon"]!.stored, now: now), .after(now.addingTimeInterval(15 * 60)))
        XCTAssertEqual(SkuaTimeline.policy(all["mild-f"]!.stored, now: now), .after(now.addingTimeInterval(30 * 60)))
        XCTAssertEqual(SkuaTimeline.policy(nil, now: now), .after(now.addingTimeInterval(30 * 60)))
    }

    // testStaleNote checks when a complication starts saying its data's age.
    func testStaleNote() {
        let fc = Scenarios.make("mild", Scenarios.Weather()).fc!
        XCTAssertNil(staleNote(fc, at: now.addingTimeInterval(29 * 60)))
        XCTAssertEqual(staleNote(fc, at: now.addingTimeInterval(45 * 60)), "45m old")
        XCTAssertEqual(staleNote(fc, at: now.addingTimeInterval(3 * 3600)), "3h old")
        XCTAssertEqual(staleNote(fc, at: now.addingTimeInterval(3 * 86_400)), "3d old")
    }

    // testMomentsStayInReach checks every Smart Stack moment in every
    // scenario: it ends after it starts and starts within the day.
    func testMomentsStayInReach() {
        let rules: [(String, MomentRule)] = [
            ("rainSoon", WatchMoments.rainSoon), ("uvHigh", WatchMoments.uvHigh),
            ("airUnhealthy", WatchMoments.airUnhealthy), ("sunsetSoon", WatchMoments.sunsetSoon),
            ("freezeTonight", WatchMoments.freezeTonight),
        ]
        for s in Scenarios.all {
            guard let fc = s.fc else { continue }
            zoned(s)
            for (name, rule) in rules {
                guard let i = rule(fc, s.date) else { continue }
                XCTAssertGreaterThan(i.end, i.start, "\(s.name) \(name)")
                XCTAssertLessThanOrEqual(i.start, s.date.addingTimeInterval(24 * 3600), "\(s.name) \(name)")
                XCTAssertGreaterThan(i.end, s.date, "\(s.name) \(name) already over")
            }
        }
        let all = Dictionary(uniqueKeysWithValues: Scenarios.all.map { ($0.name, $0) })
        XCTAssertNotNil(WatchMoments.rainSoon(all["rain-soon"]!.fc!, now: now), "rain soon does not rise")
        XCTAssertNotNil(WatchMoments.uvHigh(all["heat-f"]!.fc!, now: now), "UV 12 does not rise")
        XCTAssertNotNil(WatchMoments.airUnhealthy(all["heat-f"]!.fc!, now: now), "AQI 185 does not rise")
        XCTAssertNil(WatchMoments.rainSoon(all["mild-f"]!.fc!, now: now), "a dry day rises for rain")
    }

    // testCustomPresets checks the picker's presets: one or three values,
    // the five-minute entries only for a rain countdown, and a series behind
    // every chart.
    func testCustomPresets() {
        let fc = Scenarios.make("mild", Scenarios.Weather()).fc!
        for (name, intent) in CustomProvider.presets {
            XCTAssertEqual(intent.metrics.count, intent.layout == .trio ? 3 : 1, name)
            XCTAssertEqual(intent.fiveMinute, intent.metrics.contains(.rainNextHour), name)
            if intent.layout == .chart {
                XCTAssertNotNil(MetricReader.series(intent.metric, fc, from: now, imperial: true), "\(name): no chart")
            }
        }
        XCTAssertTrue(CustomIntent(.rainNextHour).fiveMinute)
        XCTAssertTrue(CustomIntent(.temperature, .trio, .rainChance, .rainNextHour).fiveMinute)
        XCTAssertFalse(CustomIntent(.temperature, .big, .rainNextHour).fiveMinute, "a hidden trio value counts down")
    }

    // testDesignsFitTheirShapes checks every template and preset: one
    // suitable metric per slot, and each preset on its own shape.
    func testDesignsFitTheirShapes() {
        for t in DesignTemplate.allCases {
            let d = Design(t)
            XCTAssertEqual(d.slots.count, t.slots.count, "\(t)")
            for (i, slot) in t.slots.enumerated() {
                XCTAssertTrue(slot.choices.contains(d.slots[i]), "\(t) slot \(i)")
                XCTAssertTrue(slot.choices.contains(slot.start), "\(t) slot \(i) starts on a metric it does not offer")
            }
            let junk = Design(t, Array(repeating: .moon, count: 6))
            XCTAssertEqual(junk.slots.count, t.slots.count, "\(t) junk")
        }
        XCTAssertFalse(DesignPresets.all.isEmpty)
        XCTAssertEqual(Set(DesignPresets.all.map(\.id)).count, DesignPresets.all.count, "preset ids repeat")
        for p in DesignPresets.all {
            XCTAssertTrue(p.isPreset, p.id)
            XCTAssertEqual(p.design, p.design.fitted, "\(p.id) is not fitted")
        }
        for fam in DesignFamily.allCases {
            XCTAssertFalse(DesignPresets.presets(for: fam).isEmpty, "\(fam) has no presets")
            XCTAssertTrue(DesignPresets.presets(for: fam).allSatisfy { $0.design.template.family == fam }, "\(fam)")
        }
    }

    // testPickedDesignFollowsThePhone checks a face's picked design as the
    // phone changes it: drawn while saved, the slots once deleted, and the
    // slots when it no longer suits the shape.
    func testPickedDesignFollowsThePhone() {
        let keep = DesignStore.saved()
        defer { DesignStore.save(keep) }
        let mine = SavedDesign(id: "test.ring", name: "Mine", design: Design(.ring, [.humidity]))
        DesignStore.save([mine])
        var intent = RingIntent.picking(mine)
        XCTAssertEqual(intent.design, mine.design.fitted)

        var renamed = mine
        renamed.name = "Renamed"
        renamed.design = Design(.half, [.uv])
        DesignStore.save([renamed])
        XCTAssertEqual(intent.design, renamed.design.fitted, "an edit on the phone does not reach the face")

        DesignStore.save([])
        XCTAssertEqual(intent.design, intent.own.fitted, "a deleted design still draws")

        let rect = SavedDesign(id: "test.bars", name: "Bars", design: Design(.bars))
        DesignStore.save([rect])
        intent.saved = DesignEntity(rect)
        XCTAssertEqual(intent.design, intent.own.fitted, "a rectangular design draws in a ring")
    }

    // testDesignStoreSurvivesDamage checks that a damaged save loads what it
    // can and drops the rest.
    func testDesignStoreSurvivesDamage() {
        XCTAssertEqual(DesignStore.decode(Data("not json".utf8)), [])
        XCTAssertEqual(DesignStore.decode(Data("{}".utf8)), [])
        let good = SavedDesign(id: "test.good", name: "Good", design: Design(.trio))
        let one = try! JSONEncoder().encode(good)
        let goodObj = try! JSONSerialization.jsonObject(with: one)
        let mixed = try! JSONSerialization.data(withJSONObject: [
            goodObj, ["id": "test.bad", "name": "Bad", "design": ["template": "hexagon", "slots": []]], 42,
        ])
        XCTAssertEqual(DesignStore.decode(mixed).map(\.id), ["test.good"])
    }

    // testPolarDaysHaveNoSunEvents checks that a polar night or day, which
    // the forecast marks with sunrise and sunset at the day's start, gives
    // no sunrise at midnight and no sunset moment.
    func testPolarDaysHaveNoSunEvents() {
        var w = Scenarios.Weather()
        w.sunrise = 0
        w.sunset = 0
        let fc = Scenarios.make("polar", w).fc!
        XCTAssertNil(SunEvent.next(fc, after: now.addingTimeInterval(-60)))
        XCTAssertNil(WatchMoments.sunsetSoon(fc, now: now.addingTimeInterval(-60)))
        XCTAssertNil(SunEvent.daylight(fc, at: now))
    }

    // testZoneCorrectsAGuess checks the zone a place keeps: a named zone
    // that matches the forecast stays, and one the forecast contradicts
    // gives way to the forecast's.
    func testZoneCorrectsAGuess() {
        let midnight = Date(timeIntervalSince1970: Double(1_800_000_000 - 1_800_000_000 % 86_400 + 5 * 3600))
        let chicago = TimeZone(identifier: "America/Chicago")!
        let inferred = TimeZone(secondsFromGMT: -6 * 3600)!
        XCTAssertEqual(WatchStore.zone(kept: chicago, inferred: inferred, at: midnight), chicago)
        let guessed = TimeZone(identifier: "Europe/London")!
        XCTAssertEqual(WatchStore.zone(kept: guessed, inferred: inferred, at: midnight), inferred)
        XCTAssertEqual(WatchStore.zone(kept: nil, inferred: inferred, at: midnight), inferred)
        XCTAssertEqual(WatchStore.zone(kept: chicago, inferred: nil, at: midnight), chicago)
    }

    // precipTexts gathers every text the rain metrics show in a scenario.
    private func precipTexts(_ name: String) -> [String] {
        let s = Scenarios.all.first { $0.name == name }!
        zoned(s)
        let fc = s.fc!
        var out: [String] = []
        for m in [WeatherMetric.rainNextHour, .rainChance] {
            if let r = MetricReader.read(m, fc, at: s.date, imperial: s.imperial) {
                out += [r.label, r.value, r.short, r.inline, r.corner, r.detail ?? "",
                        DesignText.brief(r), DesignText.caption(r)]
            }
            if let g = GaugeReader.read(m, fc, at: s.date, imperial: s.imperial) { out.append(g.tag) }
        }
        return out
    }

    // testSnowIsNotCalledRain checks that falling snow is named snow in every
    // rain text and gauge tag, and that rain still reads as rain.
    func testSnowIsNotCalledRain() {
        let snow = precipTexts("snow-c")
        XCTAssertFalse(snow.isEmpty)
        for text in snow {
            XCTAssertNil(text.range(of: "rain", options: .caseInsensitive), "snow-c: \(text)")
        }
        XCTAssertTrue(snow.contains { $0.contains("Snow") }, "snow-c: \(snow)")
        XCTAssertTrue(precipTexts("rain-now").contains { $0.contains("Rain") })
    }

    // number reads the number a gauge text starts with, e.g. -72 from "-72°".
    private func number(_ text: String) -> Double? {
        text.range(of: #"^[-−]?[0-9]+(\.[0-9]+)?"#, options: .regularExpression)
            .flatMap { Double(text[$0].replacingOccurrences(of: "−", with: "-")) }
    }

    // testGaugesCoverTheirValue checks that every gauge's printed ends hold
    // its value, so a reading past the scale never sits pinned at an end
    // that names a smaller number, unless that end says "and up".
    func testGaugesCoverTheirValue() {
        let scaled: [WeatherMetric] = [.temperature, .feelsLike, .wind, .gusts, .dewPoint, .pressure, .uv,
                                       .airQuality, .humidity, .rainChance, .cloudCover]
        for s in Scenarios.all {
            guard let fc = s.fc else { continue }
            zoned(s)
            for imperial in [true, false] {
                for m in scaled {
                    let ctx = "\(s.name) \(m) \(imperial ? "imperial" : "metric")"
                    if let g = GaugeReader.read(m, fc, at: s.date, imperial: imperial),
                       let v = number(g.value), let lo = number(g.low), let hi = number(g.high) {
                        XCTAssertGreaterThanOrEqual(v, lo, "\(ctx): \(g.value) below \(g.low)")
                        if !g.high.hasSuffix("+") {
                            XCTAssertLessThanOrEqual(v, hi, "\(ctx): \(g.value) above \(g.high)")
                        }
                    }
                    if let r = MetricReader.read(m, fc, at: s.date, imperial: imperial), let g = r.gauge,
                       let v = number(r.short), let lo = g.low.flatMap(number), let hi = g.high.flatMap(number) {
                        XCTAssertTrue((lo...hi).contains(v), "\(ctx): \(r.short) outside \(lo) to \(hi)")
                    }
                }
            }
        }
    }

    // scenario returns a named scenario with its zone set.
    private func scenario(_ name: String) -> Scenario {
        let s = Scenarios.all.first { $0.name == name }!
        zoned(s)
        return s
    }

    // testMissingDataMakesNoClaim checks that a forecast without days or
    // hours claims nothing it cannot know: no "No daylight left", and a
    // temperature that keeps its value on an empty track. A night forecast
    // still says the daylight is gone.
    func testMissingDataMakesNoClaim() {
        let sparse = scenario("sparse")
        XCTAssertNil(MetricReader.read(.bestHour, sparse.fc!, at: sparse.date))
        for m in [WeatherMetric.temperature, .feelsLike] {
            let g = GaugeReader.read(m, sparse.fc!, at: sparse.date, imperial: sparse.imperial)
            XCTAssertNotNil(g, "sparse \(m)")
            XCTAssertNil(g?.fraction, "sparse \(m)")
            XCTAssertNotEqual(g?.value, "--", "sparse \(m)")
        }
        let night = scenario("night")
        XCTAssertEqual(MetricReader.read(.bestHour, night.fc!, at: night.date)?.value, "No daylight left")
        let mild = scenario("mild-f")
        XCTAssertNotEqual(MetricReader.read(.bestHour, mild.fc!, at: mild.date)?.value, "No daylight left")
    }

    // testTrioTodayShowsHighAndLow checks that the trio's "Today" cell shows
    // the day's high and low, not the temperature now.
    func testTrioTodayShowsHighAndLow() {
        let s = scenario("mild-f")
        let r = MetricReader.read(.highLow, s.fc!, at: s.date, imperial: true)!
        XCTAssertEqual(r.label, "Today")
        let day = today(s.fc!, at: s.date)!
        let u = Units(imperial: true)
        XCTAssertEqual(MetricView.trioValue(r), "\(u.temp(day.highC))/\(u.temp(day.lowC))")
    }

    // under is the scale color at a gauge's fraction.
    private func under(_ fraction: Double, _ stops: [Color]) -> Color {
        stops[Int((fraction * Double(stops.count - 1)).rounded())]
    }

    // testCategoryColorsUnderTheReading checks that UV and air quality gauges
    // show the reading's own category color where the fill ends, e.g. UV 12
    // in the extreme color and AQI 185 in the unhealthy color.
    func testCategoryColorsUnderTheReading() {
        let s = scenario("heat-f")
        let fc = s.fc!
        let uv = Moment(fc, at: s.date).uv!
        let aqi = AirReads.air(fc, at: s.date)!.usAqi
        for (m, want) in [(WeatherMetric.uv, MetricReader.uvColor(uv)), (.airQuality, airColor(aqi))] {
            let g = GaugeReader.read(m, fc, at: s.date, imperial: true)!
            XCTAssertEqual(under(g.fraction!, g.stops), want, "\(m) design gauge")
            let r = MetricReader.read(m, fc, at: s.date, imperial: true)!.gauge!
            XCTAssertEqual(under(r.fraction, r.stops), want, "\(m) reading gauge")
        }
        for v in stride(from: 0, through: 300, by: 5) {
            XCTAssertEqual(under(Double(v) / 300, AirReads.airStops), airColor(v), "AQI \(v)")
        }
        for v in 0...11 {
            XCTAssertEqual(under(Double(v) / 11, MetricReader.uvStops), MetricReader.uvColor(Double(v)), "UV \(v)")
        }
    }
}
