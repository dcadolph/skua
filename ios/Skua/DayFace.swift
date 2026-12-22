import SwiftUI
import WidgetKit

// DayFace is the whole day on one extra large widget: the place and the sky
// now with Bonxie dressed for it, the next hour's rain minute by minute, the
// next twelve hours, and the days ahead. It stacks in one column when tall,
// as on the iPhone, and runs in three when wide, as on the Mac.
struct DayFace: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // fc is the forecast read.
    let fc: Forecast
    // place is the place's name.
    let place: String
    // here reports the phone's own location.
    var here = false
    // date is the moment drawn.
    let date: Date
    // size is the slot drawn in.
    let size: PhoneWidgetSize

    var body: some View {
        if size == .extraLarge {
            VStack(alignment: .leading, spacing: 10) {
                header
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        now
                        DayRain(fc: fc, date: date)
                    }
                    .frame(maxWidth: .infinity)
                    DayHours(fc: fc, date: date, count: 12, rows: 3)
                        .frame(maxWidth: .infinity)
                    DayDays(fc: fc, date: date, count: 8)
                        .frame(width: 250)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                header
                now
                DayRain(fc: fc, date: date)
                DayHours(fc: fc, date: date, count: 12, rows: 2)
                DayDays(fc: fc, date: date, count: Nowcast.hasPrecip(fc, now: date) ? 5 : 6)
                Spacer(minLength: 0)
            }
            .padding(16)
        }
    }

    // header is the place and how old the forecast is.
    private var header: some View {
        HStack {
            FacePlace(name: place, here: here)
            Spacer(minLength: 6)
            Text("As of \(fc.current.time.placeTime)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.muted)
        }
    }

    // now is the temperature, the sky, the day's range, and Bonxie in her
    // frame.
    private var now: some View {
        let m = Moment(fc, at: date)
        let day = today(fc, at: date)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 2) {
                    Text("\(f(m.tempC))").font(.system(size: 46, weight: .semibold, design: .serif))
                    Text("°").font(.system(size: 26, weight: .semibold, design: .serif)).foregroundStyle(palette.muted)
                }
                .foregroundStyle(palette.text)
                Label(m.condition, systemImage: m.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let day {
                        Text("H \(f(day.highC))°")
                        Text("L \(f(day.lowC))°").foregroundStyle(palette.muted)
                    }
                    if let a = m.apparentC { Text("Feels \(f(a))°").foregroundStyle(palette.muted) }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .fixedSize()
            }
            Spacer(minLength: 0)
            if let art = BonxieArt.asset(for: fc.current) {
                Image(art)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size == .extraLarge ? 60 : 72, height: size == .extraLarge ? 60 : 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.hair, lineWidth: 1))
                    .accessibilityLabel("Bonxie dressed for the weather")
            }
        }
    }
}

// DayCard is the faint panel each section of the extra large face sits on.
struct DayCard<Content: View>: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // title is the section's small heading.
    let title: String
    // symbol is the heading's symbol.
    let symbol: String
    // content is the section.
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.muted)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// DayRain is the next hour's rain: the minute forecast's sentence over a bar
// for each minute, or the dry line when nothing falls.
struct DayRain: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // fc is the forecast read.
    let fc: Forecast
    // date is the moment drawn.
    let date: Date

    var body: some View {
        let points = Nowcast.series(fc, now: date)
        DayCard(title: "Next hour", symbol: "umbrella.fill") {
            Text(Nowcast.sentence(fc, now: date) ?? "No minute forecast for this place.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if Nowcast.hasPrecip(fc, now: date) {
                MinuteBars(points: points)
                    .frame(height: 26)
                HStack {
                    Text("Now")
                    Spacer()
                    Text("30m")
                    Spacer()
                    Text("60m")
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(palette.muted)
            }
        }
    }
}

// MinuteBars draws a bar for each minute of the next hour, scaled to the
// heaviest minute, with a floor so a light shower still shows.
struct MinuteBars: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // points are the minutes.
    let points: [NowcastPoint]

    var body: some View {
        let peak = max(points.map(\.mmPerHour).max() ?? 0, 2)
        GeometryReader { geo in
            let w = geo.size.width / CGFloat(max(points.count, 60))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(points) { p in
                    let wet = p.mmPerHour >= Nowcast.traceMMPerHour
                    Capsule()
                        .fill(wet ? Theme.rain : palette.hair)
                        .frame(width: max(1, w - 1), height: wet ? max(3, geo.size.height * p.mmPerHour / peak) : 2)
                        .frame(width: w)
                }
            }
            .frame(height: geo.size.height, alignment: .bottom)
        }
    }
}

// DayHours is the coming hours as the hour, the sky, the temperature, and
// the chance of rain when there is one.
struct DayHours: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // fc is the forecast read.
    let fc: Forecast
    // date is the moment drawn.
    let date: Date
    // count is how many hours.
    let count: Int
    // rows is how many rows they wrap into.
    let rows: Int

    var body: some View {
        let hours = Array(fc.hourly.filter { $0.time.addingTimeInterval(3600) > date }.prefix(count))
        let per = max(1, (hours.count + rows - 1) / rows)
        let wet = hours.contains { $0.precipProb >= 10 }
        DayCard(title: "Next \(hours.count) hours", symbol: "clock") {
            VStack(spacing: 8) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(Array(hours.dropFirst(r * per).prefix(per))) { h in
                            column(h, wet: wet)
                        }
                    }
                }
            }
        }
    }

    // column is one hour, with a line for the chance of rain when any hour
    // shown has one.
    private func column(_ h: HourlyPoint, wet: Bool) -> some View {
        VStack(spacing: 2) {
            Text(h.time.placeHour).font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
            Image(systemName: conditionSymbol(h.condition, night: isNight(h.time, daily: fc.daily)))
                .font(.system(size: 15))
                .symbolRenderingMode(.multicolor)
                .frame(height: 18)
            Text("\(f(h.tempC))°").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.text)
            if wet {
                Text(h.precipProb >= 10 ? "\(h.precipProb)%" : " ")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.rain)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// DayDays is the days ahead: the day, the sky, the chance of rain, and the
// low to high span drawn against the whole stretch's range.
struct DayDays: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // fc is the forecast read.
    let fc: Forecast
    // date is the moment drawn.
    let date: Date
    // count is how many days.
    let count: Int

    var body: some View {
        let first = today(fc, at: date).map(\.date)
        let days = Array(fc.daily.drop { first != nil && $0.date < first! }.prefix(count))
        let lo = days.map(\.lowC).min() ?? 0
        let hi = days.map(\.highC).max() ?? 1
        DayCard(title: "\(days.count) days", symbol: "calendar") {
            VStack(spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                    HStack(spacing: 6) {
                        Text(i == 0 ? "Today" : d.date.formatted(Date.placeStyle.weekday(.abbreviated)))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .frame(width: 44, alignment: .leading)
                        Image(systemName: conditionSymbol(d.condition, night: false))
                            .font(.system(size: 13))
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 22)
                        Text(d.precipProb >= 10 ? "\(d.precipProb)%" : "")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.rain)
                            .frame(width: 30, alignment: .leading)
                        Text("\(f(d.lowC))°").font(.system(size: 12)).foregroundStyle(palette.muted)
                            .frame(width: 30, alignment: .trailing)
                        DaySpan(low: d.lowC, high: d.highC, lo: lo, hi: hi).frame(height: 5)
                        Text("\(f(d.highC))°").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.text)
                            .frame(width: 30, alignment: .leading)
                    }
                    .lineLimit(1)
                }
            }
        }
    }
}

// DaySpan draws a day's low to high as a colored capsule on the list's range.
struct DaySpan: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // low is the day's low in Celsius.
    let low: Double
    // high is the day's high in Celsius.
    let high: Double
    // lo is the range's bottom in Celsius.
    let lo: Double
    // hi is the range's top in Celsius.
    let hi: Double

    var body: some View {
        GeometryReader { geo in
            let span = max(hi - lo, 1)
            let x0 = (low - lo) / span * geo.size.width
            let x1 = (high - lo) / span * geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(palette.hair)
                Capsule()
                    .fill(LinearGradient(colors: [tempColor(low), tempColor(high)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(5, x1 - x0))
                    .offset(x: x0)
            }
        }
    }
}
