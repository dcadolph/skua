import SwiftUI

// Palette is one everyday look: the background, surfaces, text, accent, and
// chrome. Data colors are not part of it. Rain, the temperature scale, and the
// UV and air quality categories mean the same thing in every palette, so they
// live on Theme as fixed colors. Every view reads colors through Theme, which
// forwards to the active palette, so a palette swap recolors the whole app and
// its widgets.
struct Palette {
    // id is the stable key the palette is stored under.
    let id: String
    // name is the label shown in the palette picker.
    let name: String
    // ground is the deepest background.
    let ground: Color
    // sky is the top corner of a widget's backdrop, fading into ground.
    let sky: Color
    // surface is the card background.
    let surface: Color
    // elevated is the raised control background.
    let elevated: Color
    // text is the primary foreground.
    let text: Color
    // muted is the secondary foreground.
    let muted: Color
    // accent is the brand color for buttons, selections, and highlights.
    let accent: Color
    // hair is the thin card outline.
    let hair: Color
    // glow tints the sky backdrop, clear for none.
    let glow: Color
    // light is the light page of a palette whose cards and widget bodies are
    // dark ink tiles on it, nil for a dark palette.
    var light: LightPage? = nil
}

// LightPage is a light palette's page: its background and the text that sits
// on the page itself, outside any tile.
struct LightPage {
    // background is the page color.
    let background: Color
    // text is the primary text on the page.
    let text: Color
    // muted is the secondary text on the page.
    let muted: Color
}

extension Palette {
    // storm is the house look: obsidian and gunmetal, a cool storm-cloud corner
    // over near black, smoked glass surfaces, and a hot orange accent that is
    // Storm's alone.
    static let storm = Palette(
        id: "storm", name: "Storm",
        ground: Color(red: 0.031, green: 0.035, blue: 0.051),
        sky: Color(red: 0.098, green: 0.129, blue: 0.189),
        surface: Color(red: 0.078, green: 0.098, blue: 0.137),
        elevated: Color(red: 0.104, green: 0.129, blue: 0.178),
        text: Color(red: 0.961, green: 0.969, blue: 0.98),
        muted: Color(red: 0.647, green: 0.69, blue: 0.765),
        accent: Color(red: 1.0, green: 0.49, blue: 0.196),
        hair: Color.white.opacity(0.12),
        glow: .clear)

    // beach is tropical water: ocean teal running into petrol blue, ivory text,
    // sea glass secondary text, and a champagne gold accent.
    static let beach = Palette(
        id: "beach", name: "Beach",
        ground: Color(red: 0.01, green: 0.06, blue: 0.09),
        sky: Color(red: 0.016, green: 0.143, blue: 0.174),
        surface: Color(red: 0.03, green: 0.11, blue: 0.13),
        elevated: Color(red: 0.045, green: 0.141, blue: 0.167),
        text: Color(red: 0.98, green: 0.95, blue: 0.87),
        muted: Color(red: 0.62, green: 0.78, blue: 0.75),
        accent: Color(red: 0.93, green: 0.8, blue: 0.55),
        hair: Color.white.opacity(0.16),
        glow: Color(red: 0.1, green: 0.6, blue: 0.65))

    // night is for the dark: near black with a faint midnight indigo corner,
    // soft silver text, and a lunar lavender accent, quiet by design.
    static let night = Palette(
        id: "night", name: "Night",
        ground: Color(red: 0.0, green: 0.0, blue: 0.01),
        sky: Color(red: 0.07, green: 0.07, blue: 0.13),
        surface: Color(red: 0.035, green: 0.035, blue: 0.045),
        elevated: Color(red: 0.07, green: 0.07, blue: 0.085),
        text: Color(red: 0.78, green: 0.79, blue: 0.82),
        muted: Color(red: 0.52, green: 0.53, blue: 0.58),
        accent: Color(red: 0.66, green: 0.62, blue: 0.86),
        hair: Color.white.opacity(0.07),
        glow: .clear)

    // forest is woodland: an olive and moss corner over deep evergreen, parchment
    // text, sage secondary text, and a soft chartreuse accent.
    static let forest = Palette(
        id: "forest", name: "Forest",
        ground: Color(red: 0.02, green: 0.07, blue: 0.045),
        sky: Color(red: 0.109, green: 0.139, blue: 0.048),
        surface: Color(red: 0.04, green: 0.11, blue: 0.07),
        elevated: Color(red: 0.085, green: 0.143, blue: 0.075),
        text: Color(red: 0.95, green: 0.94, blue: 0.86),
        muted: Color(red: 0.66, green: 0.72, blue: 0.6),
        accent: Color(red: 0.8, green: 0.92, blue: 0.4),
        hair: Color.white.opacity(0.1),
        glow: Color(red: 0.12, green: 0.42, blue: 0.24))

    // dusk is the last light: a violet corner running into burnt orange, plum
    // cards, peach white text, and a sunset pink accent.
    static let dusk = Palette(
        id: "dusk", name: "Dusk",
        ground: Color(red: 0.229, green: 0.085, blue: 0.046),
        sky: Color(red: 0.179, green: 0.078, blue: 0.271),
        surface: Color(red: 0.12, green: 0.05, blue: 0.14),
        elevated: Color(red: 0.186, green: 0.088, blue: 0.225),
        text: Color(red: 1.0, green: 0.93, blue: 0.88),
        muted: Color(red: 0.78, green: 0.64, blue: 0.74),
        accent: Color(red: 1.0, green: 0.52, blue: 0.62),
        hair: Color.white.opacity(0.14),
        glow: Color(red: 0.52, green: 0.22, blue: 0.45))

    // paper is a light page under dark ink tiles: every card, widget body,
    // and complication area is ink, so the data colors stay on dark, and a
    // printer's vermilion accent reads on both.
    static let paper = Palette(
        id: "paper", name: "Paper",
        ground: Color(red: 0.06, green: 0.065, blue: 0.08),
        sky: Color(red: 0.11, green: 0.115, blue: 0.14),
        surface: Color(red: 0.09, green: 0.095, blue: 0.115),
        elevated: Color(red: 0.115, green: 0.12, blue: 0.145),
        text: Color(red: 0.96, green: 0.95, blue: 0.92),
        muted: Color(red: 0.66, green: 0.66, blue: 0.68),
        accent: Color(red: 0.85, green: 0.3, blue: 0.15),
        hair: Color.white.opacity(0.12),
        glow: .clear,
        light: LightPage(
            background: Color(red: 0.96, green: 0.95, blue: 0.92),
            text: Color(red: 0.1, green: 0.1, blue: 0.12),
            muted: Color(red: 0.36, green: 0.37, blue: 0.4)))

    // all is every palette, in picker order.
    static let all: [Palette] = [.storm, .beach, .night, .forest, .dusk, .paper]

    // named looks a palette up by id, falling back to storm.
    static func named(_ id: String?) -> Palette {
        all.first { $0.id == id } ?? .storm
    }
}

// Theme forwards the everyday colors to the active palette and holds the data
// colors, which never change with the palette. The active palette is cached and
// only re-read through reload, so the many per-frame color reads stay cheap.
enum Theme {
    // active is the palette in force right now.
    private(set) static var active: Palette = resolve()

    // reload re-reads the chosen palette.
    static func reload() { active = resolve() }

    // resolve looks up the chosen palette. A debug capture launched with
    // -SkuaShotPalette keeps that palette for the whole run, so a setting
    // synced in from iCloud or the watch cannot swap it mid-capture.
    private static func resolve() -> Palette {
        #if DEBUG
        if let shot = UserDefaults.standard.string(forKey: "SkuaShotPalette") {
            return Palette.named(shot)
        }
        #endif
        return Palette.named(SharedStore.defaults.string(forKey: themeKey))
    }

    // themeKey is the shared defaults key for the chosen everyday palette.
    static let themeKey = "skua.theme"

    // isLight reports a palette with a light page under its ink tiles.
    static var isLight: Bool { active.light != nil }
    // pageText is the primary text that sits on the page itself.
    static var pageText: Color { active.light?.text ?? active.text }
    // pageMuted is the secondary text that sits on the page itself.
    static var pageMuted: Color { active.light?.muted ?? active.muted }
    // pageScheme is the system look for the page: light on a light page.
    static var pageScheme: ColorScheme { isLight ? .light : .dark }
    // page is the background a sheet's content sits on: the light page, or
    // ground on a dark palette.
    static var page: Color { active.light?.background ?? active.ground }

    // The everyday colors forward to the active palette.
    static var ground: Color { active.ground }
    static var sky: Color { active.sky }
    static var surface: Color { active.surface }
    static var elevated: Color { active.elevated }
    static var text: Color { active.text }
    static var muted: Color { active.muted }
    static var accent: Color { active.accent }
    static var hair: Color { active.hair }
    static var glow: Color { active.glow }

    // The data colors are the same in every palette.
    // warn is the alarm color.
    static let warn = Color(red: 1.0, green: 0.302, blue: 0.427)
    // rain is the precipitation hue.
    static let rain = Color(red: 0.22, green: 0.663, blue: 1.0)
    // blue is the cool data hue.
    static let blue = Color(red: 0.29, green: 0.56, blue: 1.0)
    // cyan is the bright cool data hue.
    static let cyan = Color(red: 0.2, green: 0.85, blue: 0.95)
    // teal is the sea data hue.
    static let teal = Color(red: 0.18, green: 0.87, blue: 0.78)
    // green is the calm data hue.
    static let green = Color(red: 0.24, green: 0.87, blue: 0.6)
    // yellow is the sun data hue.
    static let yellow = Color(red: 1.0, green: 0.8, blue: 0.2)
    // amber is the warm data hue.
    static let amber = Color(red: 1.0, green: 0.68, blue: 0.25)
    // purple is the night data hue.
    static let purple = Color(red: 0.7, green: 0.56, blue: 1.0)
    // violet is the storm data hue.
    static let violet = Color(red: 0.56, green: 0.38, blue: 0.99)
    // slate is the neutral data hue.
    static let slate = Color(red: 0.6, green: 0.66, blue: 0.78)
}

// PaletteKey carries a palette through the view environment, so one widget can
// draw in its own palette while the app keeps the everyday one.
private struct PaletteKey: EnvironmentKey {
    // defaultValue is the everyday palette.
    static var defaultValue: Palette { Theme.active }
}

extension EnvironmentValues {
    // palette is the palette views draw their everyday colors in.
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// tempColor maps a Celsius temperature onto the cold-to-hot ramp, matching the
// web client's scale exactly.
func tempColor(_ c: Double) -> Color {
    let cold = (0.369, 0.627, 1.0)
    let mild = (0.278, 0.82, 0.651)
    let warm = (0.961, 0.655, 0.259)
    let hot = (1.0, 0.365, 0.365)

    func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> Color {
        Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
    }
    switch c {
    case ...0: return mix(cold, cold, 0)
    case ...12: return mix(cold, mild, c / 12)
    case ...24: return mix(mild, warm, (c - 12) / 12)
    case ...36: return mix(warm, hot, (c - 24) / 12)
    default: return mix(hot, hot, 0)
    }
}

// conditionSymbol maps a condition string to an SF Symbol, night aware.
func conditionSymbol(_ condition: String, night: Bool) -> String {
    let c = condition.lowercased()
    if c.contains("thunder") { return "cloud.bolt.rain.fill" }
    if ["snow", "flurries", "blizzard", "sleet", "wintry", "ice", "freez"].contains(where: c.contains) {
        return "cloud.snow.fill"
    }
    if c.contains("drizzle") { return "cloud.drizzle.fill" }
    if c.contains("rain") || c.contains("shower") { return "cloud.rain.fill" }
    if c.contains("fog") || c.contains("mist") { return "cloud.fog.fill" }
    if c.contains("overcast") || c == "cloudy" || c.contains("mostly cloudy") { return "cloud.fill" }
    if c.contains("partly") || c.contains("mainly") || c.contains("cloud") {
        return night ? "cloud.moon.fill" : "cloud.sun.fill"
    }
    if c.contains("clear") || c.contains("sunny") || c.contains("hot") {
        return night ? "moon.stars.fill" : "sun.max.fill"
    }
    if c.contains("wind") || c.contains("breez") || c.contains("blustery") { return "wind" }
    if c.contains("haz") || c.contains("smoke") || c.contains("dust") {
        return night ? "moon.haze.fill" : "sun.haze.fill"
    }
    if c.contains("cold") || c.contains("frigid") { return "thermometer.snowflake" }
    return "cloud.fill"
}

// imperialUnits reports the chosen measurement system, imperial by default.
// The watch keeps it in the App Group, where its complications read it too.
// The phone keeps it in its own defaults and copies it to the App Group,
// where its widgets, which have no defaults of their own, read it.
func imperialUnits() -> Bool {
    #if os(watchOS)
    SharedStore.defaults.object(forKey: "skua.imperial") as? Bool ?? true
    #else
    UserDefaults.standard.object(forKey: "skua.imperial") as? Bool
        ?? SharedStore.defaults.object(forKey: "skua.imperial") as? Bool ?? true
    #endif
}

// f converts Celsius to the display temperature in the chosen units.
func f(_ c: Double) -> Int {
    imperialUnits() ? Int((c * 1.8 + 32).rounded()) : Int(c.rounded())
}

// mph converts kph to the display speed in the chosen units.
func mph(_ kph: Double) -> Int {
    imperialUnits() ? Int((kph * 0.621371).rounded()) : Int(kph.rounded())
}

// unitSpeed is the speed label for the chosen units.
func unitSpeed() -> String { imperialUnits() ? "mph" : "km/h" }

// spokenUnits spells out the units VoiceOver would read as letters.
func spokenUnits(_ s: String) -> String {
    s.replacingOccurrences(of: "km/h", with: "kilometers per hour")
}

// unitText is a line that may hold a speed, spelled out for VoiceOver.
func unitText(_ s: String) -> Text { Text(s).accessibilityLabel(spokenUnits(s)) }

// unitPressure is the pressure label for the chosen units.
func unitPressure() -> String { imperialUnits() ? "inHg" : "hPa" }

// pressureText is a pressure with its unit in the chosen units.
func pressureText(_ hPa: Double, imperial: Bool = imperialUnits()) -> String {
    imperial ? String(format: "%.2f inHg", hPa * 0.02953) : "\(Int(hPa.rounded())) hPa"
}

// distanceText is a distance with its unit in the chosen units.
func distanceText(_ km: Double, imperial: Bool = imperialUnits()) -> String {
    imperial ? String(format: "%.1f mi", km * 0.621371) : String(format: "%.1f km", km)
}

// rainText is a depth of rain with its unit in the chosen units.
func rainText(_ mm: Double, imperial: Bool = imperialUnits()) -> String {
    imperial ? String(format: "%.2f in", mm * 0.0393701) : String(format: "%.1f mm", mm)
}

// unitTemp is the temperature label for the chosen units.
func unitTemp() -> String { imperialUnits() ? "°F" : "°C" }

// lightningColor climbs from a calm yellow watch to an angry red as risk rises.
func lightningColor(_ level: Int) -> Color {
    switch level {
    case 1: return Theme.yellow
    case 2: return Theme.amber
    case 3: return Theme.accent
    case 4: return Theme.warn
    default: return Theme.muted
    }
}

// countdownText renders the wait until a moment as "2h 14m", "47m", or "Now".
func countdownText(to date: Date) -> String {
    let s = Int(date.timeIntervalSinceNow)
    if s <= 0 { return "Now" }
    let h = s / 3600
    let m = (s % 3600) / 60
    return h > 0 ? "\(h)h \(m)m" : "\(m)m"
}
