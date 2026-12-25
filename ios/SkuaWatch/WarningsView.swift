import SwiftUI

// WarningWords are the words the watch uses for official warnings, on the
// shown place's clock.
enum WarningWords {
    // until says when a warning ends, like "Until 6:45 PM", with the day when
    // that is not today and the date when it is a week off or more. It is nil
    // when no end is stated.
    static func until(_ a: WeatherAlert, now: Date) -> String? {
        a.end.map { "Until \(when($0, now: now, spoken: false))" }
    }

    // spoken is the Now page's line as VoiceOver reads it, like "Tornado
    // Warning, until 6:45 PM. 2 more.", empty with no warnings.
    static func spoken(_ alerts: [WeatherAlert], now: Date) -> String {
        guard let worst = alerts.first else { return "" }
        let ends = worst.end.map { ", until \(when($0, now: now, spoken: true))" } ?? ""
        return "\(worst.event)\(ends)." + (alerts.count > 1 ? " \(alerts.count - 1) more." : "")
    }

    // more counts the warnings past the one named, like "+2", nil for none.
    static func more(_ alerts: [WeatherAlert]) -> String? {
        alerts.count > 1 ? "+\(alerts.count - 1)" : nil
    }

    // advice is what to do, or the headline when the office says nothing. The
    // office breaks its lines for a wide page, so each paragraph is rejoined.
    static func advice(_ a: WeatherAlert) -> String {
        let text = a.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return a.headline }
        return text.components(separatedBy: "\n\n")
            .map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
            .joined(separator: "\n\n")
    }

    // when formats an end in the place's zone, with the weekday in full when
    // it is spoken.
    private static func when(_ end: Date, now: Date, spoken: Bool) -> String {
        let cal = PlaceClock.calendar
        if cal.isDate(end, inSameDayAs: now) { return end.placeTime }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: end)).day ?? 0
        let day = days < 7 ? Date.placeStyle.weekday(spoken ? .wide : .abbreviated)
            : Date.placeStyle.month(spoken ? .wide : .abbreviated).day()
        return "\(end.formatted(day)) \(end.placeTime)"
    }
}

// WarningLine names the worst warning on the Now page, in its severity's
// color, and counts the rest.
struct WarningLine: View {
    // alerts are the standing warnings, most severe first.
    let alerts: [WeatherAlert]

    var body: some View {
        if let worst = alerts.first {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(worst.event)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let more = WarningWords.more(alerts) {
                    Text(more).fixedSize()
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(severityColor(worst.severity))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WarningWords.spoken(alerts, now: Date()))
        }
    }
}

// UncheckedLine says the last check for warnings failed, in the age line's style.
struct UncheckedLine: View {
    // words are the line's text.
    static let words = "Couldn't check for warnings"

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Text(Self.words)
            .font(.caption2)
            .foregroundStyle(Theme.muted)
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.7)
    }
}

// WarningsPage lists the standing warnings, most severe first: the name, when
// it ends, where, and what to do. It ends with a button that checks again.
struct WarningsPage: View {
    // warnings are the warnings for the place shown.
    @ObservedObject var warnings: WatchWarnings
    // again is the check the button runs.
    @ObservedObject var again: CheckAgain

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if warnings.standing.isEmpty, !warnings.unchecked {
                    Text("No warnings now.").font(.footnote)
                }
                ForEach(Array(warnings.standing.enumerated()), id: \.offset) { _, a in
                    WarningEntry(alert: a)
                }
                if warnings.unchecked { UncheckedLine() }
                Button { Task { await again.tap() } } label: {
                    HStack(spacing: 6) {
                        Text("Check again")
                        CheckMark(running: again.running)
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                }
                .accessibilityLabel("Check again")
                .accessibilityValue(again.running ? "Checking" : "")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Warnings")
    }
}

// WarningEntry is one warning on the Warnings page.
struct WarningEntry: View {
    // alert is the warning shown.
    let alert: WeatherAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(alert.event)
                .font(.headline)
                .foregroundStyle(severityColor(alert.severity))
                .accessibilityAddTraits(.isHeader)
            if let until = WarningWords.until(alert, now: Date()) {
                Text(until).font(.footnote)
            }
            Text(alert.area)
                .font(.caption2)
                .foregroundStyle(Theme.muted)
            Text(WarningWords.advice(alert))
                .font(.footnote)
                .padding(.top, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
