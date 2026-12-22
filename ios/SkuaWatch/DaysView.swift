import SwiftUI

// DaysPage lists the ten-day forecast: the day, the sky, the rain chance, and
// the low to high span drawn against the whole stretch's range.
struct DaysPage: View {
    // fc is the forecast on screen.
    let fc: Forecast

    var body: some View {
        let days = Array(fc.daily.prefix(10))
        let lo = days.map(\.lowC).min() ?? 0
        let hi = days.map(\.highC).max() ?? 1
        ScrollView {
            VStack(spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                    DayRow(day: d, today: i == 0, lo: lo, hi: hi)
                }
            }
        }
        .navigationTitle("Ten days")
        .containerBackground(Theme.violet.opacity(0.16).gradient, for: .tabView)
    }
}

// DayRow is one day of the ten-day list.
struct DayRow: View {
    // day is the day shown.
    let day: DailyPoint
    // today marks the first row, labeled Today.
    let today: Bool
    // lo is the lowest low across the list, in Celsius.
    let lo: Double
    // hi is the highest high across the list, in Celsius.
    let hi: Double

    var body: some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(today ? "Today" : day.date.formatted(Date.placeStyle.weekday(.abbreviated)))
                    .font(.footnote)
                if day.precipProb >= 10 {
                    Text("\(day.precipProb)%")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.rain)
                }
            }
            .frame(width: 40, alignment: .leading)
            Image(systemName: conditionSymbol(day.condition, night: false))
                .symbolRenderingMode(.multicolor)
                .font(.footnote)
                .frame(width: 20)
            Text("\(f(day.lowC))°")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .frame(width: 30, alignment: .trailing)
            SpanBar(low: day.lowC, high: day.highC, lo: lo, hi: hi)
                .frame(height: 4)
            Text("\(f(day.highC))°")
                .font(.footnote)
                .frame(width: 30, alignment: .leading)
        }
        .lineLimit(1)
    }
}

// SpanBar draws a day's low to high as a colored capsule on the list's range.
struct SpanBar: View {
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
                Capsule().fill(Theme.hair)
                Capsule()
                    .fill(LinearGradient(colors: [tempColor(low), tempColor(high)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, x1 - x0))
                    .offset(x: x0)
            }
        }
    }
}
