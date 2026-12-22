import Foundation

// ForecastMemo keeps, for each place, the first and last forecast shown today and
// the last one shown yesterday, so the app can say what changed since yesterday
// and correct itself during the day. It keeps only those, as JSON in one file.
enum ForecastMemo {
    // Entry is one place's memory: the latest forecast of the latest day, and the
    // latest forecast of the day before it when the app was opened then.
    struct Entry: Codable, Equatable {
        // day is the date the latest forecast was shown, as yyyy-MM-dd.
        var day: String
        // json is the latest forecast shown that day.
        var json: String
        // firstJSON is the first forecast shown that day.
        var firstJSON: String?
        // firstAt is when the first forecast of the day was shown.
        var firstAt: Date?
        // priorDay is the date of the prior forecast, as yyyy-MM-dd.
        var priorDay: String?
        // priorJSON is the last forecast shown on priorDay.
        var priorJSON: String?
    }

    // fileURL is where the memo lives, replaceable in tests.
    static var fileURL: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("forecast-memo.json")

    // Recall is what the memo hands back after recording a forecast.
    struct Recall: Equatable {
        // yesterday is the last forecast shown yesterday, nil when there is none.
        var yesterday: String?
        // first is the first forecast shown today.
        var first: String?
        // firstAt is when the first forecast of today was shown.
        var firstAt: Date?
    }

    // record stores the forecast now shown at place and recalls yesterday's last
    // forecast there and today's first.
    static func record(_ json: String, place: String, now: Date = Date(),
                       calendar: Calendar = .current) -> Recall {
        var all = load()
        let entry = next(all[place], json: json, now: now, calendar: calendar)
        all[place] = entry
        if !TestRun.isOn {
            save(all)
        }
        return Recall(yesterday: yesterday(entry, now: now, calendar: calendar),
                      first: entry.firstJSON, firstAt: entry.firstAt)
    }

    // next rolls an entry forward: a new day moves the latest forecast into the
    // prior slot before the new one takes its place.
    static func next(_ entry: Entry?, json: String, now: Date, calendar: Calendar) -> Entry {
        let today = dayKey(now, calendar: calendar)
        guard var entry else { return Entry(day: today, json: json, firstJSON: json, firstAt: now) }
        if entry.day != today {
            entry.priorDay = entry.day
            entry.priorJSON = entry.json
            entry.day = today
            entry.firstJSON = json
            entry.firstAt = now
        }
        entry.json = json
        return entry
    }

    // yesterday returns the prior forecast only when it is from the day before.
    static func yesterday(_ entry: Entry?, now: Date, calendar: Calendar) -> String? {
        guard let entry, let prior = entry.priorJSON,
              let before = calendar.date(byAdding: .day, value: -1, to: now),
              entry.priorDay == dayKey(before, calendar: calendar) else { return nil }
        return prior
    }

    // placeKey names a place by its coordinate to about a kilometer.
    static func placeKey(lat: Double, lon: Double) -> String {
        String(format: "%.2f,%.2f", lat, lon)
    }

    // dayKey formats a date as yyyy-MM-dd in the calendar's time zone.
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // load reads every place's entry, empty when the file is missing or unreadable.
    private static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: fileURL),
              let all = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return all
    }

    // save writes every place's entry, ignoring failure since the memo is a nicety.
    private static func save(_ all: [String: Entry]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
