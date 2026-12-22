import SwiftUI

// HeroScene is a vivid, instantly readable weather world behind the hero: a
// condition-driven sky, a real sun or moon, soft clouds, rolling hills, and the
// skua perched on the crest. Bright and clear, so a glance reads the weather.
struct HeroScene: View {
    // scene classifies the sky.
    let scene: SkyScene
    // dayFraction is the sun's progress from sunrise (0) to sunset (1); outside
    // that range it is night.
    let dayFraction: Double
    // arcX is the span of widths, as fractions, the sun or moon travels across.
    var arcX: ClosedRange<Double> = 0.30...0.70
    // arcY is the height, as a fraction, of the arc's ends.
    var arcY: Double = 0.54
    // arcRise is how far, as a fraction of the height, the arc climbs at noon.
    var arcRise: Double = 0.12
    // bodyScale sizes the sun or moon, for small scenes like the menu bar.
    var bodyScale: CGFloat = 1
    // cover is how much of the sky cloud hides, and whether fog lies low.
    var cover: SkyCover = .clear
    // motion pauses the drifting clouds and weather while nobody is watching.
    private var motion = MotionGate()

    var body: some View {
        ZStack {
            LinearGradient(colors: skyColors, startPoint: .top, endPoint: .bottom)
            TimelineView(.animation(minimumInterval: frameInterval, paused: motion.paused || still)) { timeline in
                Canvas { ctx, size in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    if isNight && !deck { drawStars(&ctx, size, t) }
                    if !deck { drawCelestial(&ctx, size) }
                    if deck { drawDeck(&ctx, size, t) } else { drawClouds(&ctx, size, t) }
                    drawMoonGlow(&ctx, size)
                    if scene == .rain || scene == .storm { drawRain(&ctx, size, t) }
                    if scene == .snow { drawSnow(&ctx, size, t) }
                    drawHills(&ctx, size)
                    if cover.fog { drawFog(&ctx, size) }
                }
            }
            // A soft top scrim keeps white hero text legible on bright skies.
            LinearGradient(
                colors: [Color.black.opacity(0.26), .clear],
                startPoint: .top, endPoint: .center)
            // A soft bottom scrim keeps the voice line legible over the hills, no
            // matter where the traveling sun sits.
            LinearGradient(
                colors: [.clear, Color.black.opacity(0.34)],
                startPoint: .center, endPoint: .bottom)
            // A gentle vignette frames the scene without dimming the day.
            RadialGradient(
                colors: [.clear, Color.black.opacity(0.18)],
                center: .center, startRadius: 130, endRadius: 360)
        }
        .drawingGroup()
    }

    // still reports a scene where nothing moves, a clear day, so it draws once.
    private var still: Bool { !isNight && !hasClouds && !falling }

    // falling reports rain or snow, which need a smooth frame rate.
    private var falling: Bool { scene == .rain || scene == .storm || scene == .snow }

    // frameInterval is the slowest redraw that still looks smooth: falling
    // weather at 24 a second, drifting clouds and twinkling stars at 10.
    private var frameInterval: Double { falling ? 1.0 / 24.0 : 1.0 / 10.0 }

    // hasClouds reports whether drifting clouds or a cloud deck are drawn.
    private var hasClouds: Bool { deck || cover.fraction >= 0.1 }

    // deck reports one continuous cloud deck across the sky: overcast, and
    // every wet sky.
    private var deck: Bool {
        cover.fraction >= 0.85 || scene == .rain || scene == .storm || scene == .snow
    }

    // isNight reports whether the sun is down.
    private var isNight: Bool { dayFraction < 0 || dayFraction > 1 }

    // goldenHour warms clear skies near sunrise and sunset.
    private var goldenHour: Bool {
        scene == .clearDay && ((dayFraction > -0.02 && dayFraction < 0.16) || (dayFraction > 0.84 && dayFraction < 1.02))
    }

    // skyColors is the vivid gradient for the current sky, warming at the edges
    // of the day.
    private var skyColors: [Color] {
        if goldenHour {
            return [Color(red: 0.55, green: 0.22, blue: 0.22), Color(red: 0.92, green: 0.55, blue: 0.3)]
        }
        return scene.vivid
    }

    // celestialPoint is the sun's or moon's center. It travels a lower-middle
    // arc so it clears the temperature readout at the top-left and the
    // conditions at the top-right.
    private func celestialPoint(_ size: CGSize) -> (CGFloat, CGFloat) {
        let f = isNight ? 0.5 : min(1, max(0, dayFraction))
        let x = size.width * (arcX.lowerBound + f * (arcX.upperBound - arcX.lowerBound))
        let y = size.height * (arcY - sin(f * .pi) * arcRise)
        return (x, y)
    }

    // drawCelestial paints a rayed sun by day or a crescent moon by night.
    private func drawCelestial(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let (x, y) = celestialPoint(size)

        if isNight {
            let r: CGFloat = 22 * bodyScale
            // Glow.
            ctx.fill(
                Path(ellipseIn: CGRect(x: x - r * 2.4, y: y - r * 2.4, width: r * 4.8, height: r * 4.8)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.18), .clear]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 2.4))
            // Full pale disc, then a shadow disc offset to carve a crescent.
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                with: .color(Color(red: 0.92, green: 0.93, blue: 0.98)))
            ctx.fill(
                Path(ellipseIn: CGRect(
                    x: x - r + 9 * bodyScale, y: y - r - 3 * bodyScale, width: 2 * r, height: 2 * r)),
                with: .color(skyColors[0]))
        } else {
            let r: CGFloat = 28 * bodyScale
            let sun = goldenHour ? Color(red: 1.0, green: 0.85, blue: 0.5) : Color(red: 1.0, green: 0.86, blue: 0.35)
            // Warm glow.
            ctx.fill(
                Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)),
                with: .radialGradient(
                    Gradient(colors: [sun.opacity(0.5), .clear]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 3))
            // Rays.
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi
                let inner = r * 1.35
                let outer = r * 1.85
                var ray = Path()
                ray.move(to: CGPoint(x: x + cos(a) * inner, y: y + sin(a) * inner))
                ray.addLine(to: CGPoint(x: x + cos(a) * outer, y: y + sin(a) * outer))
                ctx.stroke(ray, with: .color(sun), style: StrokeStyle(lineWidth: 4 * bodyScale, lineCap: .round))
            }
            // Disc.
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                with: .color(sun))
        }
    }

    // drawClouds paints separate drifting clouds for a partly or mostly cloudy
    // sky. Their size follows the card's height and their number its width, so
    // the share of sky covered matches the cover on any card. Every cloud
    // drifts at one speed, evenly spaced around its loop, so as one leaves at
    // the right another enters at the left and the count on screen holds.
    private func drawClouds(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let f = cover.fraction
        guard f >= 0.1 else { return }
        let h = Double(size.height)
        let w = Double(size.width)
        let s = h * (0.08 + 0.14 * f)
        let top = h * 0.02
        let band = h * 0.58
        let n = max(2, Int((f * w * band / (3.7 * s * s) * (1 + f)).rounded()))
        let reach = 3.2 * s
        let lap = w + reach
        let speed = 4 * h / 280
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: h / 56))
            for i in 0..<n {
                let jitter = (Self.unit(i, 0x3A) - 0.5) * lap / Double(n) * 0.5
                let x = (Double(i) / Double(n) * lap + jitter + t * speed)
                    .truncatingRemainder(dividingBy: lap) - reach / 2
                let y = top + (Double(i) * 0.618 + 0.2).truncatingRemainder(dividingBy: 1) * band
                drawCloud(&layer, x: x, y: y, s: s * (0.8 + 0.4 * Self.unit(i, 0x7C)))
            }
        }
    }

    // drawCloud fills one cloud centered at x and y as three overlapping
    // ellipses, shaded from its top to its underside.
    private func drawCloud(_ ctx: inout GraphicsContext, x: Double, y: Double, s: Double) {
        var path = Path()
        path.addEllipse(in: CGRect(x: x - s * 1.6, y: y - s * 0.5, width: s * 3.2, height: s * 1.2))
        path.addEllipse(in: CGRect(x: x - s * 0.9, y: y - s * 0.95, width: s * 1.8, height: s * 1.6))
        path.addEllipse(in: CGRect(x: x + s * 0.1, y: y - s * 0.7, width: s * 1.5, height: s * 1.3))
        let (hi, lo) = cloudColors
        ctx.fill(path, with: .linearGradient(
            Gradient(colors: [hi, lo]),
            startPoint: CGPoint(x: x, y: y - s * 0.95), endPoint: CGPoint(x: x, y: y + s * 0.7)))
    }

    // cloudColors is a separate cloud's top and underside. Night clouds are
    // solid dark blue gray, lit faintly from below and never brighter than the
    // sky's lower edge, so they hide the stars and moon behind them.
    private var cloudColors: (Color, Color) {
        if isNight {
            return (Color(red: 0.075, green: 0.085, blue: 0.135), Color(red: 0.12, green: 0.135, blue: 0.2))
        }
        return (.white.opacity(0.8), Color(red: 0.8, green: 0.84, blue: 0.9).opacity(0.8))
    }

    // drawDeck covers the sky with one continuous cloud deck, its lower edge a
    // row of soft billows drifting slowly. Rain darkens it and storm darkens it
    // most.
    private func drawDeck(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let h = Double(size.height)
        let w = Double(size.width)
        let base = h * 0.66
        let r = h * 0.16
        let step = r * 1.5
        let count = Int((w / step).rounded(.up)) + 2
        let lap = Double(count) * step
        let speed = 3 * h / 280
        var path = Path(CGRect(x: -r, y: -h * 0.2, width: w + 2 * r, height: base + h * 0.2))
        for i in 0..<count {
            let x = (Double(i) * step + t * speed).truncatingRemainder(dividingBy: lap) - step
            let ry = r * (0.35 + 0.35 * Self.unit(i, 0x2D))
            path.addEllipse(in: CGRect(x: x - r, y: base - ry, width: 2 * r, height: 2 * ry))
        }
        let (hi, lo) = deckColors
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: h / 40))
            layer.fill(path, with: .linearGradient(
                Gradient(colors: [hi, lo]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: base + r)))
        }
    }

    // deckColors is the deck's top and underside, solid so no star or sun
    // shows through. Snow by day is a step lighter than overcast, and night
    // decks follow the night clouds.
    private var deckColors: (Color, Color) {
        switch (scene, isNight) {
        case (.storm, true):
            return (Color(red: 0.03, green: 0.03, blue: 0.06), Color(red: 0.06, green: 0.055, blue: 0.1))
        case (.storm, false):
            return (Color(red: 0.2, green: 0.2, blue: 0.28), Color(red: 0.3, green: 0.29, blue: 0.38))
        case (.rain, true):
            return (Color(red: 0.04, green: 0.05, blue: 0.08), Color(red: 0.07, green: 0.085, blue: 0.125))
        case (.rain, false):
            return (Color(red: 0.36, green: 0.41, blue: 0.5), Color(red: 0.46, green: 0.5, blue: 0.58))
        case (.snow, false):
            return (Color(red: 0.68, green: 0.72, blue: 0.78), Color(red: 0.8, green: 0.83, blue: 0.88))
        case (_, true):
            return (Color(red: 0.075, green: 0.085, blue: 0.135), Color(red: 0.12, green: 0.135, blue: 0.2))
        case (_, false):
            return (Color(red: 0.6, green: 0.65, blue: 0.72), Color(red: 0.74, green: 0.78, blue: 0.84))
        }
    }

    // drawMoonGlow lays a soft glow where the moon sits once cloud is in the
    // sky, so a moon behind thin cloud still shows as light. Rain and storm
    // decks are too thick for it.
    private func drawMoonGlow(_ ctx: inout GraphicsContext, _ size: CGSize) {
        guard isNight, hasClouds, scene != .rain, scene != .storm else { return }
        let (x, y) = celestialPoint(size)
        let r = 22 * bodyScale * 2.6
        ctx.fill(
            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
            with: .radialGradient(
                Gradient(colors: [Color.white.opacity(deck ? 0.1 : 0.08), .clear]),
                center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
    }

    // drawFog lays a low haze over the lower half of the sky, softening the
    // hills and whatever else sits behind it.
    private func drawFog(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let haze = isNight ? Color(red: 0.32, green: 0.36, blue: 0.46).opacity(0.34) : Color.white.opacity(0.42)
        let top = size.height * 0.5
        ctx.fill(
            Path(CGRect(x: 0, y: top, width: size.width, height: size.height - top)),
            with: .linearGradient(
                Gradient(colors: [haze.opacity(0), haze, haze]),
                startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: size.height)))
    }

    // unit is a fixed pseudo-random number from 0 to 1 for an index and seed,
    // so each cloud keeps its own size and place from frame to frame.
    private static func unit(_ i: Int, _ seed: Int) -> Double {
        let v = sin(Double(i) * 12.9898 + Double(seed) * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    // drawStars scatters a twinkling field on the night sky.
    private func drawStars(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        var rng = SeededGen(seed: 0x51A7)
        for _ in 0..<60 {
            let x = Double.random(in: 0...1, using: &rng) * size.width
            let y = Double.random(in: 0...0.6, using: &rng) * size.height
            let phase = Double.random(in: 0...6.28, using: &rng)
            let tw = 0.4 + 0.6 * abs(sin(t * 0.9 + phase))
            ctx.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)),
                with: .color(.white.opacity(0.7 * tw)))
        }
    }

    // drawRain streaks the sky during rain and storms.
    private func drawRain(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        var rng = SeededGen(seed: 0x0A17)
        for _ in 0..<50 {
            let x0 = Double.random(in: 0...1, using: &rng)
            let speed = Double.random(in: 340...560, using: &rng)
            let off = Double.random(in: 0...900, using: &rng)
            let y = (t * speed + off).truncatingRemainder(dividingBy: Double(size.height * 0.85))
            var p = Path()
            p.move(to: CGPoint(x: x0 * size.width, y: y))
            p.addLine(to: CGPoint(x: x0 * size.width - 3, y: y + 13))
            ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1)
        }
    }

    // drawSnow drifts flakes down the sky.
    private func drawSnow(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        var rng = SeededGen(seed: 0x5107)
        for _ in 0..<45 {
            let x0 = Double.random(in: 0...1, using: &rng)
            let speed = Double.random(in: 40...90, using: &rng)
            let off = Double.random(in: 0...600, using: &rng)
            let y = (t * speed + off).truncatingRemainder(dividingBy: Double(size.height * 0.85))
            let x = x0 * size.width + sin(t + off) * 8
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)),
                with: .color(.white.opacity(0.7)))
        }
    }

    // drawHills lays two rolling ridges so the sky meets ground, with the skua
    // on the near crest.
    private func drawHills(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let bottom = skyColors.last ?? .blue
        // Far ridge, a shade darker than the sky.
        var far = Path()
        let fy = size.height * 0.78
        far.move(to: CGPoint(x: 0, y: size.height))
        far.addLine(to: CGPoint(x: 0, y: fy + 6))
        far.addCurve(
            to: CGPoint(x: size.width, y: fy),
            control1: CGPoint(x: size.width * 0.3, y: fy - 30),
            control2: CGPoint(x: size.width * 0.66, y: fy + 22))
        far.addLine(to: CGPoint(x: size.width, y: size.height))
        far.closeSubpath()
        ctx.fill(far, with: .color(mix(bottom, .black, 0.42)))

        // Near ridge, darkest, carrying the perch peak.
        var near = Path()
        let ny = size.height * 0.9
        near.move(to: CGPoint(x: 0, y: size.height))
        near.addLine(to: CGPoint(x: 0, y: ny + 8))
        near.addCurve(
            to: CGPoint(x: size.width * 0.72, y: ny - 22),
            control1: CGPoint(x: size.width * 0.26, y: ny + 16),
            control2: CGPoint(x: size.width * 0.52, y: ny - 26))
        near.addCurve(
            to: CGPoint(x: size.width, y: ny + 8),
            control1: CGPoint(x: size.width * 0.86, y: ny - 18),
            control2: CGPoint(x: size.width * 0.95, y: ny))
        near.addLine(to: CGPoint(x: size.width, y: size.height))
        near.closeSubpath()
        ctx.fill(near, with: .color(mix(bottom, .black, 0.66)))
    }

    // mix interpolates two colors in RGB.
    private func mix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let (ar, ag, ab, _) = a.rgba
        let (br, bg, bb, _) = b.rgba
        return Color(red: ar + (br - ar) * t, green: ag + (bg - ag) * t, blue: ab + (bb - ab) * t)
    }
}

extension SkyScene {
    // vivid is the bright gradient the hero paints for this sky, top to
    // bottom, so a glance at a color reads the weather.
    var vivid: [Color] {
        switch self {
        case .clearDay:
            // Bright, saturated daytime blue: rich but unmistakably daylight.
            return [Color(red: 0.13, green: 0.44, blue: 0.82), Color(red: 0.36, green: 0.64, blue: 0.92)]
        case .clearNight:
            return [Color(red: 0.012, green: 0.02, blue: 0.09), Color(red: 0.05, green: 0.08, blue: 0.2)]
        case .cloudyDay:
            return [Color(red: 0.32, green: 0.42, blue: 0.56), Color(red: 0.52, green: 0.62, blue: 0.74)]
        case .cloudyNight:
            return [Color(red: 0.03, green: 0.04, blue: 0.09), Color(red: 0.09, green: 0.11, blue: 0.2)]
        case .rain:
            return [Color(red: 0.14, green: 0.2, blue: 0.32), Color(red: 0.26, green: 0.35, blue: 0.5)]
        case .storm:
            return [Color(red: 0.1, green: 0.09, blue: 0.2), Color(red: 0.22, green: 0.19, blue: 0.36)]
        case .snow:
            return [Color(red: 0.34, green: 0.44, blue: 0.56), Color(red: 0.54, green: 0.64, blue: 0.76)]
        }
    }
}

// SeededGen is a small deterministic generator for stable scenery.
struct SeededGen: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
