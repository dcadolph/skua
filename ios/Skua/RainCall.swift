import Foundation

// RainCall builds the short rain fact shown in the hero chip row.
enum RainCall {
    // make returns the rain call for a forecast, nil when there is no nowcast
    // and nothing falls now. It reads the forecast through the same Nowcast
    // the watch and the rain alert use, so the chip, the watch, and the alert
    // agree to the minute, and the chip never calls a rain the alert would not.
    static func make(_ fc: Forecast, now: Date) -> String? {
        let what = Nowcast.word(fc, now: now)
        switch Nowcast.outlook(fc, now: now) {
        case .unknown:
            return nil
        case .falling:
            return "\(what) now"
        case .starts(let at, _):
            let mins = Nowcast.minutesUntil(at, now: now)
            return mins <= 1 ? "\(what) now" : "\(what) ~\(mins)m"
        case .dry(let through):
            let mins = Nowcast.minutesUntil(through, now: now) / 15 * 15
            return mins > 0 ? "Dry next \(mins)m" : nil
        }
    }
}
