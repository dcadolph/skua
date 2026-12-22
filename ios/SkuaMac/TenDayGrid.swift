import CoreLocation
import SwiftUI
import WeatherKit

// TenDayHours holds ten days of hourly forecast for the grid. The shared
// forecast keeps 48 hours, since the voice and the flight plan read every hour
// it holds, so the grid asks WeatherKit for its own longer run.
@MainActor
final class TenDayHours: ObservableObject {
    // hours is every forecast hour from the start of today, in order.
    @Published private(set) var hours: [HourlyPoint] = []
    private var fetchedAt: Date?
    private var fetchedFor: CLLocationCoordinate2D?
    // wanted is the latest coordinate asked for, so a slow answer for another
    // place is dropped.
    private var wanted: CLLocationCoordinate2D?

    // days is how many days the grid covers, today included.
    static let days = 10
    // staleAfter is how old the hours may get before they are fetched again.
    private static let staleAfter: TimeInterval = 30 * 60

    // load fetches the hours for a coordinate when they are stale or for
    // another place. When WeatherKit cannot answer, it shows the hours the
    // shown forecast already holds.
    func load(_ coord: CLLocationCoordinate2D, fallback: [HourlyPoint]) async {
        if let at = fetchedAt, let was = fetchedFor, Date().timeIntervalSince(at) < Self.staleAfter,
            abs(was.latitude - coord.latitude) < 0.0001, abs(was.longitude - coord.longitude) < 0.0001 {
            return
        }
        if let was = wanted, !WeatherStore.near(was, coord) { hours = fallback }
        wanted = coord
        do {
            let got = try await Self.fetch(coord)
            guard isWanted(coord) else { return }
            hours = got
            fetchedAt = Date()
            fetchedFor = coord
        } catch {
            guard isWanted(coord) else { return }
            hours = fallback
            fetchedAt = nil
        }
    }

    // isWanted reports whether a coordinate is still the one being shown.
    private func isWanted(_ coord: CLLocationCoordinate2D) -> Bool {
        wanted.map { WeatherStore.near($0, coord) } ?? false
    }

    // fetch asks WeatherKit for every hour from the start of the place's day
    // through the last day the grid shows.
    private static func fetch(_ coord: CLLocationCoordinate2D) async throws -> [HourlyPoint] {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: WeatherKitProvider.disableKey) { throw CancellationError() }
        #endif
        let cal = TenDayGrid.placeCalendar
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: days, to: start) ?? start
        let hours = try await WeatherService.shared.weather(
            for: CLLocation(latitude: coord.latitude, longitude: coord.longitude),
            including: .hourly(startDate: start, endDate: end))
        return hours.forecast.map { WeatherKitMapper.hourlyPoint(WKHourSnapshot($0)) }
    }
}

// GridMetric is what the grid's cells color by.
enum GridMetric: String, CaseIterable, Identifiable {
    case temperature = "Temperature"
    case rain = "Rain"
    case wind = "Wind"
    case clouds = "Clouds"

    var id: String { rawValue }
}

// TenDayGrid lays the next ten days out by the hour: a row per day, a column
// per hour, each cell colored by the chosen measure. Pointing at a cell reads
// that hour out, and within the hero's two days it moves the whole window to
// that hour, as the hero's own strip does.
struct TenDayGrid: View {
    let hours: [HourlyPoint]
    let forecast: Forecast
    @Binding var scrub: Int?
    @AppStorage("skua.mac.gridMetric") private var metric: GridMetric = .temperature
    @State private var hover: Date?
    // rowWidth is the width of a row's cells, measured for mapping the pointer.
    @State private var rowWidth: CGFloat = 0

    // labelWidth is the day column's width.
    private static let labelWidth: CGFloat = 164
    // rowHeight is each day's height.
    private static let rowHeight: CGFloat = 30
    // gap is the space between cells.
    private static let gap: CGFloat = 2

    // placeCalendar counts days and hours on the shown place's clock.
    static var placeCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = PlaceClock.zone
        return cal
    }

    var body: some View {
        let rows = self.rows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                header
                axis
                VStack(spacing: Self.gap) {
                    ForEach(rows, id: \.start) { row in
                        HStack(spacing: 8) {
                            dayLabel(row)
                            cells(row)
                        }
                        .frame(height: Self.rowHeight)
                    }
                }
                legend
            }
            .padding(20)
            .background {
                if Theme.isLight {
                    RoundedRectangle(cornerRadius: 20).fill(Theme.surface)
                } else {
                    RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.45))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hair, lineWidth: 1))
        }
    }

    // Row is one day of the grid: its start, its forecast day when known, and
    // its 24 hours, nil where the forecast has no hour.
    private struct Row {
        let start: Date
        let day: DailyPoint?
        let hours: [HourlyPoint?]
    }

    // rows groups the hours into days on the place's clock.
    private var rows: [Row] {
        let cal = Self.placeCalendar
        var byHour: [Date: HourlyPoint] = [:]
        for h in hours { byHour[h.time] = h }
        let today = cal.startOfDay(for: Date())
        return (0..<TenDayHours.days).compactMap { offset -> Row? in
            guard let start = cal.date(byAdding: .day, value: offset, to: today) else { return nil }
            let cells = (0..<24).map { i -> HourlyPoint? in
                cal.date(byAdding: .hour, value: i, to: start).flatMap { byHour[$0] }
            }
            guard cells.contains(where: { $0 != nil }) else { return nil }
            let day = forecast.daily.first { cal.isDate($0.date, inSameDayAs: start.addingTimeInterval(12 * 3600)) }
            return Row(start: start, day: day, hours: cells)
        }
    }

    // header names the grid, reads out the hour under the pointer, and picks
    // the measure.
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Label("Ten days by the hour", systemImage: "square.grid.3x3.fill")
                .typeFont(size: 15, weight: .semibold)
                .foregroundStyle(Theme.text)
            Text(readout)
                .typeFont(size: 13, weight: .medium)
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .lineLimit(1)
            Spacer(minLength: 8)
            Picker("Measure", selection: $metric) {
                ForEach(GridMetric.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    // readout is the hour under the pointer in words, or a hint when none is.
    private var readout: String {
        guard let at = hover, let h = hours.first(where: { $0.time == at }) else {
            return "Point at an hour to read it."
        }
        let when = at.formatted(Date.placeStyle.weekday(.abbreviated).hour())
        var parts = ["\(when)", "\(f(h.tempC))°", h.condition, "\(h.falls.capitalized) \(h.precipProb)%",
                     "Wind \(mph(h.windKph)) \(unitSpeed())"]
        if let c = h.cloudCover { parts.append("Clouds \(c)%") }
        return parts.joined(separator: " · ")
    }

    // axis labels every third hour above the cells.
    private var axis: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: Self.labelWidth, height: 1)
            GeometryReader { geo in
                let w = geo.size.width / 24
                ForEach(Array(stride(from: 0, to: 24, by: 3)), id: \.self) { i in
                    Text(Self.hourName(i))
                        .typeFont(size: 10, weight: .semibold)
                        .foregroundStyle(Theme.muted)
                        .position(x: w * CGFloat(i) + w / 2, y: 6)
                }
            }
            .frame(height: 12)
        }
    }

    // hourName is a short clock label like "6a" or "12p".
    private static func hourName(_ i: Int) -> String {
        let h = i % 12 == 0 ? 12 : i % 12
        return "\(h)\(i < 12 ? "a" : "p")"
    }

    // dayLabel is the day's name, its sky, and its high and low.
    private func dayLabel(_ row: Row) -> some View {
        let cal = Self.placeCalendar
        let name = cal.isDateInToday(row.start)
            ? "Today" : row.start.formatted(Date.placeStyle.weekday(.abbreviated).day())
        return HStack(spacing: 6) {
            Text(name)
                .typeFont(size: 13, weight: .semibold)
                .foregroundStyle(Theme.text)
                .frame(width: 64, alignment: .leading)
            if let d = row.day {
                Image(systemName: conditionSymbol(d.condition, night: false))
                    .symbolRenderingMode(.multicolor)
                    .typeFont(size: 12)
                    .frame(width: 18)
                Text("\(f(d.highC))°")
                    .typeFont(size: 12, weight: .semibold)
                    .foregroundStyle(tempColor(d.highC))
                Text("\(f(d.lowC))°")
                    .typeFont(size: 12, weight: .medium)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .frame(width: Self.labelWidth)
    }

    // cells draws a day's 24 hours, with sunrise and sunset ticks and a line
    // at the present moment, and tracks the pointer.
    private func cells(_ row: Row) -> some View {
        let now = Date()
        return Canvas { ctx, size in
            let w = size.width / 24
            for (i, h) in row.hours.enumerated() {
                let rect = CGRect(x: CGFloat(i) * w, y: 0, width: w - Self.gap, height: size.height)
                let path = Path(roundedRect: rect, cornerRadius: 4)
                guard let h else {
                    ctx.fill(path, with: .color(Theme.hair.opacity(0.4)))
                    continue
                }
                let past = h.time.addingTimeInterval(3600) <= now
                ctx.fill(path, with: .color(color(h).opacity(past ? 0.25 : 1)))
                if w >= 26, let value = value(h) {
                    let text = Text(value)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(past ? 0.4 : 0.95))
                    ctx.draw(text, at: CGPoint(x: rect.midX, y: rect.midY))
                }
                if h.time == hover {
                    ctx.stroke(path, with: .color(.white), lineWidth: 2)
                }
            }
            if let d = row.day {
                for t in [d.sunrise, d.sunset] {
                    let x = x(of: t, in: row, width: size.width)
                    guard let x else { continue }
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 0))
                    tick.addLine(to: CGPoint(x: x, y: 5))
                    tick.move(to: CGPoint(x: x, y: size.height - 5))
                    tick.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(tick, with: .color(Theme.amber), lineWidth: 2)
                }
            }
            if let x = x(of: now, in: row, width: size.width) {
                var line = Path()
                line.move(to: CGPoint(x: x, y: -1))
                line.addLine(to: CGPoint(x: x, y: size.height + 1))
                ctx.stroke(line, with: .color(.white), lineWidth: 2)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                pointAt(p, in: row)
            case .ended:
                hover = nil
                scrub = nil
            }
        }
    }

    // pointAt selects the hour under the pointer, and the hero's matching
    // hour when it holds one.
    private func pointAt(_ p: CGPoint, in row: Row) {
        let width = rowWidth
        guard width > 0 else { return }
        let i = Int(p.x / (width / 24))
        guard row.hours.indices.contains(i), let h = row.hours[i] else {
            hover = nil
            return
        }
        guard hover != h.time else { return }
        hover = h.time
        scrub = forecast.hourly.firstIndex { $0.time == h.time }
        Haptics.tick()
    }

    // x places a moment across a row, nil when it falls outside the day.
    private func x(of t: Date, in row: Row, width: CGFloat) -> CGFloat? {
        let s = t.timeIntervalSince(row.start)
        guard s >= 0, s < 24 * 3600 else { return nil }
        return CGFloat(s / (24 * 3600)) * width
    }

    // color is an hour's cell color for the chosen measure.
    private func color(_ h: HourlyPoint) -> Color {
        switch metric {
        case .temperature:
            return tempColor(h.tempC).opacity(0.85)
        case .rain:
            let p = Double(h.precipProb) / 100
            return p < 0.05 ? Theme.hair.opacity(0.6) : Theme.rain.opacity(0.18 + 0.82 * p)
        case .wind:
            let k = min(1, h.windKph / 45)
            let calm = Color(red: 0.278, green: 0.82, blue: 0.651)
            let strong = Color(red: 0.961, green: 0.655, blue: 0.259)
            return (k > 0.66 ? strong : calm).opacity(0.15 + 0.8 * k)
        case .clouds:
            let c = Double(h.cloudCover ?? 0) / 100
            return Color(red: 0.75, green: 0.8, blue: 0.88).opacity(0.08 + 0.6 * c)
        }
    }

    // value is the number a cell shows for the chosen measure, nil when the
    // cell is better left blank.
    private func value(_ h: HourlyPoint) -> String? {
        switch metric {
        case .temperature: return "\(f(h.tempC))"
        case .rain: return h.precipProb >= 10 ? "\(h.precipProb)" : nil
        case .wind: return "\(mph(h.windKph))"
        case .clouds: return h.cloudCover.map { "\($0)" }
        }
    }

    // legend explains the marks that are not numbers.
    private var legend: some View {
        HStack(spacing: 16) {
            Label("Sunrise and sunset", systemImage: "sun.horizon.fill")
                .foregroundStyle(Theme.amber)
            Label("Now", systemImage: "line.diagonal")
            Text(unitNote)
        }
        .labelStyle(.titleAndIcon)
        .typeFont(size: 11, weight: .medium)
        .foregroundStyle(Theme.muted)
        .padding(.leading, Self.labelWidth + 8)
    }

    // unitNote names the unit the cells are in.
    private var unitNote: String {
        switch metric {
        case .temperature: return imperialUnits() ? "Degrees F" : "Degrees C"
        case .rain: return "Chance of rain, percent"
        case .wind: return "Wind in \(unitSpeed())"
        case .clouds: return "Cloud cover, percent"
        }
    }
}
