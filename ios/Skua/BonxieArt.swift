import Foundation

// BonxieArt picks Bonxie's picture for one forecast hour by the same rules the
// core's HourArt follows, so the watch, which cannot run the core, dresses her
// the same way the phone does.
enum BonxieArt {
    // rainRateMM is the hourly precipitation that counts as rain whatever the
    // condition says, matching the core.
    private static let rainRateMM = 0.5

    // name returns the core's picture name for an hour, e.g. "rain", or an
    // empty string for a storm, which gets no picture.
    static func name(condition: String, precipMM: Double, apparentC: Double, windKph: Double,
                     gustKph: Double, isDay: Bool) -> String {
        let c = condition.lowercased()
        if c.contains("thunder") { return "" }
        if c.contains("snow") || c.contains("sleet") || c.contains("ice") || c.contains("freezing") {
            return "cold"
        }
        if c.contains("rain") || c.contains("shower") || c.contains("drizzle") || precipMM >= rainRateMM {
            return "rain"
        }
        if c.contains("fog") || c.contains("mist") { return "fog" }
        if apparentC >= 33 { return "hot" }
        if apparentC <= 0 { return "cold" }
        return isDay ? "clear" : "night"
    }

    // asset returns the picture's tile asset name for an hour of the forecast,
    // e.g. "BonxieRainTile", nil for a storm.
    static func asset(for h: HourlyPoint, daily: [DailyPoint]) -> String? {
        tile(name(
            condition: h.condition, precipMM: h.precipMM, apparentC: h.apparentTempC ?? h.tempC,
            windKph: h.windKph, gustKph: h.windGustKph ?? h.windKph, isDay: !isNight(h.time, daily: daily)))
    }

    // asset returns the picture's tile asset name for the current conditions,
    // nil for a storm.
    static func asset(for c: Current) -> String? {
        tile(name(
            condition: c.condition, precipMM: c.precipMM, apparentC: c.apparentTempC,
            windKph: c.windKph, gustKph: c.windGustKph, isDay: c.isDay))
    }

    // tile turns a picture name into its tile asset name, nil for the empty name.
    private static func tile(_ name: String) -> String? {
        guard let first = name.first else { return nil }
        return "Bonxie" + first.uppercased() + name.dropFirst() + "Tile"
    }
}
