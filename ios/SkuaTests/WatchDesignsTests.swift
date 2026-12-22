import XCTest

@testable import Skua

// WatchDesignsTests checks the gauge scales, the design model, its presets,
// its storage, and its trip to the watch.
final class WatchDesignsTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // minutes builds an hour of minutes wet from start to stop.
    private func minutes(from start: Int, to stop: Int) -> [MinutePoint] {
        (0..<61).map { i in
            MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: i >= start && i < stop ? 1.5 : 0,
                        chance: i >= start && i < stop ? 1 : 0,
                        kind: i >= start && i < stop ? "rain" : "none")
        }
    }

    // testFractionClampsToTheScale checks the scale arithmetic at and past
    // its ends.
    func testFractionClampsToTheScale() {
        XCTAssertEqual(GaugeMath.fraction(5, from: 0, to: 10), 0.5)
        XCTAssertEqual(GaugeMath.fraction(-3, from: 0, to: 10), 0)
        XCTAssertEqual(GaugeMath.fraction(40, from: 0, to: 10), 1)
        XCTAssertEqual(GaugeMath.fraction(1010, from: 980, to: 1040), 0.5)
        XCTAssertEqual(GaugeMath.fraction(5, from: 10, to: 10), 0)
        XCTAssertEqual(GaugeMath.fraction(5, from: 10, to: 0), 0)
        XCTAssertEqual(GaugeMath.fraction(.nan, from: 0, to: 10), 0)
        XCTAssertEqual(GaugeMath.fraction(.infinity, from: 0, to: 10), 0)
    }

    // testFixedScales checks each fixed scale places the forecast's value.
    func testFixedScales() {
        let fc = WatchFixture.forecast(moon: MoonInfo(phase: 0.3, illumination: 0.62, name: "Waxing gibbous", index: 3))
        let want: [(WeatherMetric, Double, String, String, String)] = [
            (.rainChance, 0.10, "10%", "0", "100"),
            (.humidity, 0.65, "65%", "0", "100"),
            (.cloudCover, 0.40, "40%", "0", "100"),
            (.uv, 3.0 / 11, "3", "0", "11"),
            (.wind, 20 * 0.621371 / 50, "12", "0", "50"),
            (.gusts, 35 * 0.621371 / 50, "22", "0", "50"),
            (.dewPoint, 4.0 / 24, "39°", "32", "75"),
            (.pressure, 35.0 / 60, "29.97", "28.94", "30.71"),
            (.visibility, 16.0 / 16.1, "9.9", "0", "10+"),
            (.moon, 0.62, "62%", "0", "100"),
        ]
        for (metric, fraction, value, low, high) in want {
            let g = GaugeReader.read(metric, fc, at: now, imperial: true)
            XCTAssertEqual(g?.fraction ?? -1, fraction, accuracy: 0.001, "\(metric)")
            XCTAssertEqual(g?.value, value, "\(metric)")
            XCTAssertEqual(g?.low, low, "\(metric)")
            XCTAssertEqual(g?.high, high, "\(metric)")
            XCTAssertFalse(g?.stops.isEmpty ?? true, "\(metric)")
        }
        let metric = GaugeReader.read(.wind, fc, at: now, imperial: false)
        XCTAssertEqual(metric?.value, "20")
        XCTAssertEqual(metric?.unit, "km/h")
        XCTAssertEqual(metric?.high, "80")
        XCTAssertEqual(GaugeReader.read(.rainChance, fc, at: now)?.tag, "Rain")
    }

    // testTemperatureSitsOnTheDay checks the temperature scales run from the
    // day's low to its high, and hold at the ends.
    func testTemperatureSitsOnTheDay() {
        let fc = WatchFixture.forecast()
        let t = GaugeReader.read(.temperature, fc, at: now, imperial: true)
        XCTAssertEqual(t?.fraction ?? -1, 0.6, accuracy: 0.001)
        XCTAssertEqual(t?.value, "50°")
        XCTAssertEqual(t?.low, "39")
        XCTAssertEqual(t?.high, "57")
        XCTAssertEqual(GaugeReader.read(.feelsLike, fc, at: now, imperial: true)?.fraction ?? -1, 0.4, accuracy: 0.001)
        let hot = WatchFixture.forecast(current: WatchFixture.current(tempC: 30))
        XCTAssertEqual(GaugeReader.read(.temperature, hot, at: now)?.fraction, 1)
        let flat = WatchFixture.forecast(daily: [WatchFixture.day(high: 10, low: 10)])
        let unscaled = GaugeReader.read(.temperature, flat, at: now, imperial: true)
        XCTAssertNil(unscaled?.fraction)
        XCTAssertEqual(unscaled?.value, "50°")
        XCTAssertEqual(unscaled?.low, "")
        XCTAssertEqual(unscaled?.high, "")
    }

    // testSunProgressDayAndNight checks the sun's ring by day, by night, and
    // before a sunrise with no sunset on record.
    func testSunProgressDayAndNight() {
        let fc = WatchFixture.forecast(daily: [WatchFixture.day(), WatchFixture.day(dayOffset: 1)])
        let day = GaugeReader.read(.sun, fc, at: now)
        XCTAssertEqual(day?.fraction ?? -1, 0.1, accuracy: 0.001)
        XCTAssertEqual(day?.tag, "Sunset")
        XCTAssertEqual(day?.value, now.addingTimeInterval(9 * 3600).placeHourMinute)
        let night = GaugeReader.read(.sun, fc, at: now.addingTimeInterval(10 * 3600))
        XCTAssertEqual(night?.fraction ?? -1, 1.0 / 14, accuracy: 0.001)
        XCTAssertEqual(night?.tag, "Sunrise")
        XCTAssertEqual(night?.value, now.addingTimeInterval(23 * 3600).placeHourMinute)
        let early = now.addingTimeInterval(-2 * 3600)
        XCTAssertEqual(SunEvent.lastSunset(fc, before: early), now.addingTimeInterval(-15 * 3600))
        XCTAssertEqual(GaugeReader.read(.sun, fc, at: early)?.fraction ?? -1, 13.0 / 14, accuracy: 0.001)
        let known = Forecast(
            source: "test", location: fc.location, moon: nil, yesterday: WatchFixture.day(sunrise: -25, sunset: -14.5),
            current: fc.current, minutely: nil, hourly: fc.hourly, daily: fc.daily, minutes: nil)
        XCTAssertEqual(SunEvent.lastSunset(known, before: early), now.addingTimeInterval(-14.5 * 3600))
    }

    // testRainCountdown checks the rain ring fills as rain nears, empties as
    // it runs out, and sits empty through a dry hour.
    func testRainCountdown() {
        let soon = GaugeReader.read(.rainNextHour, WatchFixture.forecast(minutes: minutes(from: 25, to: 61)), at: now)
        XCTAssertEqual(soon?.fraction ?? -1, 35.0 / 60, accuracy: 0.001)
        XCTAssertEqual(soon?.value, "25m")
        XCTAssertEqual(soon?.tag, "Rain in")
        XCTAssertEqual(soon?.low, "60m")
        XCTAssertEqual(soon?.high, "0m")
        let falling = GaugeReader.read(.rainNextHour, WatchFixture.forecast(minutes: minutes(from: 0, to: 15)), at: now)
        XCTAssertEqual(falling?.fraction ?? -1, 15.0 / 60, accuracy: 0.001)
        XCTAssertEqual(falling?.tag, "Rain for")
        let dry = GaugeReader.read(.rainNextHour, WatchFixture.forecast(minutes: minutes(from: 0, to: 0)), at: now)
        XCTAssertEqual(dry?.fraction, 0)
        XCTAssertEqual(dry?.value, "Dry")
        XCTAssertEqual(dry?.tag, "Next hr")
        XCTAssertNil(GaugeReader.read(.rainNextHour, WatchFixture.forecast(), at: now))
    }

    // testOnlyRangedMetricsHaveGauges checks which metrics a ring can take.
    func testOnlyRangedMetricsHaveGauges() {
        let fc = WatchFixture.forecast()
        for m in [WeatherMetric.highLow, .condition, .bestHour, .bonxie] {
            XCTAssertFalse(m.ranged)
            XCTAssertNil(GaugeReader.read(m, fc, at: now))
        }
        XCTAssertEqual(WeatherMetric.ringChoices.count, 15)
        XCTAssertTrue(WeatherMetric.ringChoices.allSatisfy(\.ranged))
        XCTAssertEqual(Set(WeatherMetric.ringChoices), Set(WeatherMetric.allCases.filter(\.ranged)))
        XCTAssertFalse(WeatherMetric.valueChoices.contains(.bonxie))
        XCTAssertTrue(WeatherMetric.valueChoices.contains(.condition))
        XCTAssertNil(GaugeReader.read(.moon, fc, at: now))
    }

    // testGustsReadsItsOwnValue checks the gust metric and its units.
    func testGustsReadsItsOwnValue() {
        let fc = WatchFixture.forecast()
        let g = MetricReader.read(.gusts, fc, at: now, imperial: true)
        XCTAssertEqual(g?.value, "22 mph")
        XCTAssertEqual(g?.inline, "Gusts 22 mph")
        XCTAssertEqual(MetricReader.read(.gusts, fc, at: now, imperial: false)?.value, "35 km/h")
        XCTAssertEqual(MetricReader.series(.gusts, fc, from: now, imperial: false)?.first?.value, 35)
    }

    // testDesignFitsItsTemplate checks a design always holds one suitable
    // metric per slot.
    func testDesignFitsItsTemplate() {
        for t in DesignTemplate.allCases {
            XCTAssertEqual(Design(t).slots.count, t.slots.count, "\(t)")
            XCTAssertEqual(Design(t).slots, t.slots.map(\.start), "\(t)")
            XCTAssertTrue(t.slots.allSatisfy { $0.choices.contains($0.start) }, "\(t)")
        }
        XCTAssertEqual(Design(.rings, [.condition, .bonxie, .condition]).slots, [.humidity, .uv, .condition])
        XCTAssertEqual(Design(.rings, [.wind]).slots, [.wind, .uv, .rainChance])
        XCTAssertEqual(Design(.pair, [.wind, .gusts, .uv, .moon]).slots, [.wind, .gusts])
        XCTAssertEqual(Design(.line, [.bonxie, .bestHour]).slots, [.rainChance, .bestHour])
        var broken = Design(.trio)
        broken.slots = [.condition]
        XCTAssertEqual(broken.fitted.slots, [.rainChance, .humidity, .uv])
        XCTAssertEqual(broken.metric(0), .rainChance)
        XCTAssertEqual(broken.metric(9), .uv)
        XCTAssertEqual(Design(.ring, [.rainChance, .rainChance]).summary, "Chance of rain")
        XCTAssertTrue(Design(.ring, [.rainNextHour, .temperature]).countsDown)
        XCTAssertFalse(Design(.ring).countsDown)
    }

    // testTemplatesCoverEveryFamily checks each shape has templates and each
    // slot offers only what suits it.
    func testTemplatesCoverEveryFamily() {
        XCTAssertEqual(DesignTemplate.templates(for: .circular), [.rings, .halves, .twin, .ring, .half])
        XCTAssertEqual(DesignTemplate.templates(for: .corner), [.cornerGauge])
        XCTAssertEqual(DesignTemplate.templates(for: .rectangular), [.trio, .pair, .gaugeText, .bars])
        XCTAssertEqual(DesignTemplate.templates(for: .inline), [.line])
        for t in DesignTemplate.allCases {
            for slot in t.slots {
                XCTAssertEqual(slot.choices.allSatisfy(\.ranged), slot.ranged, "\(t) \(slot.title)")
            }
        }
    }

    // testPresetsAreSound checks every preset is whole, unique, and placed.
    func testPresetsAreSound() {
        let all = DesignPresets.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for p in all {
            XCTAssertTrue(p.isPreset, p.id)
            XCTAssertEqual(p.design, p.design.fitted, p.id)
            XCTAssertFalse(p.name.isEmpty, p.id)
        }
        for fam in DesignFamily.allCases {
            let list = DesignPresets.presets(for: fam)
            XCTAssertGreaterThanOrEqual(list.count, 4, "\(fam)")
            XCTAssertEqual(Set(list.map(\.name)).count, list.count, "\(fam)")
        }
        let first = DesignPresets.presets(for: .circular).first
        XCTAssertEqual(first?.design, Design(.halves, [.humidity, .uv, .rainChance]))
    }

    // testStoreRoundTripAndLimits checks what the store writes and reads.
    func testStoreRoundTripAndLimits() {
        let mine = SavedDesign(id: "A", name: "Morning run", design: Design(.rings, [.humidity, .uv, .temperature]))
        let other = SavedDesign(id: "B", name: "Sailing", design: Design(.bars, [.wind, .gusts, .pressure]))
        let back = DesignStore.decode(DesignStore.encode([mine, DesignPresets.all[0], other, mine]))
        XCTAssertEqual(back, [mine, other])
        let many = (0..<40).map { SavedDesign(id: "\($0)", name: "D\($0)", design: Design(.ring)) }
        XCTAssertEqual(DesignStore.decode(DesignStore.encode(many)).count, DesignStore.limit)
        XCTAssertEqual(DesignStore.decode(Data("not json".utf8)), [])
        let mixed = """
        [{"id":"A","name":"Good","design":{"template":"ring","slots":["uv","uv"]}},
         {"id":"B","name":"From a newer app","design":{"template":"hologram","slots":["uv"]}},
         {"id":"C","name":"Odd slots","design":{"template":"rings","slots":["condition"]}}]
        """
        let read = DesignStore.decode(Data(mixed.utf8))
        XCTAssertEqual(read.map(\.id), ["A", "C"])
        XCTAssertEqual(read.last?.design.slots, [.humidity, .uv, .rainChance])
    }

    // testNewNameAvoidsTakenNames checks the suggested names.
    func testNewNameAvoidsTakenNames() {
        XCTAssertEqual(DesignStore.newName(.rings, among: []), "Double ring")
        let one = [SavedDesign(id: "A", name: "Double ring", design: Design(.rings))]
        XCTAssertEqual(DesignStore.newName(.rings, among: one), "Double ring 2")
        let two = one + [SavedDesign(id: "B", name: "Double ring 2", design: Design(.rings))]
        XCTAssertEqual(DesignStore.newName(.rings, among: two), "Double ring 3")
        XCTAssertEqual(DesignStore.newName(.half, among: two), "Half ring")
    }

    // testBriefTextAndLines checks the short texts beside the gauges.
    func testBriefTextAndLines() {
        let fc = WatchFixture.forecast()
        func brief(_ m: WeatherMetric) -> String? {
            MetricReader.read(m, fc, at: now, imperial: true).map(DesignText.brief)
        }
        XCTAssertEqual(brief(.temperature), "50°")
        XCTAssertEqual(brief(.feelsLike), "Feels 46°")
        XCTAssertEqual(brief(.rainChance), "Rain 10%")
        XCTAssertEqual(brief(.uv), "UV 3")
        XCTAssertEqual(brief(.wind), "12 mph NW")
        XCTAssertEqual(brief(.gusts), "Gusts 22 mph")
        XCTAssertEqual(brief(.humidity), "Humid 65%")
        XCTAssertEqual(brief(.highLow), "H 57° L 39°")
        XCTAssertEqual(brief(.sun), "Sunset \(now.addingTimeInterval(9 * 3600).placeTime)")
        XCTAssertEqual(DesignText.line([.rainChance, .humidity], fc, at: now, imperial: true), "Rain 10% · Humid 65%")
        XCTAssertEqual(DesignText.line([.moon, .uv], fc, at: now, imperial: true), "UV 3")
        XCTAssertNil(DesignText.line([.moon], fc, at: now))
        let wind = MetricReader.read(.wind, fc, at: now, imperial: true)
        XCTAssertEqual(wind.map(DesignText.caption), "mph")
        XCTAssertEqual(MetricReader.read(.rainChance, fc, at: now).map(DesignText.caption), "Rain")
        XCTAssertEqual(MetricReader.read(.humidity, fc, at: now).map(DesignText.caption), "Humid")
        let spoken = DesignText.spoken(Design(.rings, [.humidity, .uv, .humidity]), fc, at: now, imperial: true)
        XCTAssertEqual(spoken, "Humidity 65%, UV 3 moderate")
    }

    // testScaleNotes checks the builder's sentence about each kind of scale.
    func testScaleNotes() {
        let fc = WatchFixture.forecast(minutes: minutes(from: 0, to: 0),
                                       moon: MoonInfo(phase: 0.3, illumination: 0.62, name: "Waxing gibbous", index: 3))
        func note(_ m: WeatherMetric) -> String? {
            GaugeReader.read(m, fc, at: now, imperial: true).map(DesignText.scaleNote)
        }
        XCTAssertEqual(note(.wind), "Now 12 mph, on a scale from 0 to 50.")
        XCTAssertEqual(note(.humidity), "Now 65%, on a scale from 0 to 100.")
        XCTAssertEqual(note(.temperature), "Now 50°, between today's low of 39 and high of 57.")
        XCTAssertEqual(note(.moon), "Now 62% lit.")
        XCTAssertEqual(note(.rainNextHour), "Now Dry. Fills as rain or snow nears within the hour, and drains as it runs out.")
        XCTAssertEqual(note(.sun)?.hasPrefix("Next is sunset at "), true)
        XCTAssertNil(note(.condition))
    }

    // testMomentsFollowTheDesignsValues checks a design rises only for the
    // moments its own values matter.
    func testMomentsFollowTheDesignsValues() {
        let wet = WatchFixture.forecast(minutes: minutes(from: 25, to: 40))
        XCTAssertEqual(Design(.trio, [.rainChance, .humidity, .wind]).moments(wet, now: now).count, 1)
        XCTAssertEqual(Design(.trio, [.wind, .humidity, .gusts]).moments(wet, now: now).count, 0)
        let bright = WatchFixture.forecast(hourly: (0..<8).map { WatchFixture.hour($0, uv: 8) })
        XCTAssertEqual(Design(.bars, [.uv, .humidity, .wind]).moments(bright, now: now).count, 1)
        let dusk = now.addingTimeInterval(8.5 * 3600)
        XCTAssertEqual(Design(.pair, [.sun, .moon]).moments(WatchFixture.forecast(), now: dusk).count, 1)
        XCTAssertEqual(Design(.pair, [.sun, .moon]).moments(WatchFixture.forecast(), now: now).first?.duration, 3600)
    }

    // testDesignsTravelInThePhoneContext checks the designs reach the watch,
    // and that a phone sending none leaves the field empty.
    func testDesignsTravelInThePhoneContext() {
        let settings = SyncSettings(imperial: true, severeAlerts: true, rainAlerts: true, changedAt: now)
        let mine = SavedDesign(id: "A", name: "Morning run", design: Design(.halves, [.humidity, .uv, .rainChance]))
        let ctx = PhoneContext(settings: settings, shown: nil, places: [], sentAt: now, designs: [mine])
        let got = WatchSync.unpack(PhoneContext.self, from: WatchSync.pack(ctx, as: WatchSync.contextKey), key: WatchSync.contextKey)
        XCTAssertEqual(got?.designs, [mine])
        let bare = PhoneContext(settings: settings, shown: nil, places: [], sentAt: now)
        let back = WatchSync.unpack(PhoneContext.self, from: WatchSync.pack(bare, as: WatchSync.contextKey), key: WatchSync.contextKey)
        XCTAssertNotNil(back)
        XCTAssertNil(back?.designs)
    }

    // testTrimmedKeepsYesterday checks a pushed forecast keeps last night's
    // sunset for the sun's ring.
    func testTrimmedKeepsYesterday() {
        let base = WatchFixture.forecast()
        let fc = Forecast(
            source: "test", location: base.location, moon: nil, yesterday: WatchFixture.day(sunrise: -25, sunset: -15),
            current: base.current, minutely: nil, hourly: base.hourly, daily: base.daily, minutes: nil)
        XCTAssertEqual(WatchSync.trimmed(fc, now: now).yesterday?.sunset, now.addingTimeInterval(-15 * 3600))
    }
}
