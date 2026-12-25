import Foundation
import UserNotifications

// WarningClaim tells the other device which official warnings this one has
// posted, by id, so the person is told once.
struct WarningClaim: Codable, Equatable {
    // ids are the warnings posted.
    let ids: [String]
}

// WarningAlert holds the rule both devices post official warnings by: Severe
// and Extreme only, once each, and never one that has ended.
enum WarningAlert {
    // kept is how many posted warnings a device remembers.
    static let kept = 50

    // told is how many of its own the phone repeats with each word to the watch.
    static let told = 10

    // due returns the warnings to post, pure so tests can check it. enabled is
    // the weather alerts switch and the system's permission together, defers is
    // set when the other device posts for this place, and seen are the ids
    // either device has posted.
    static func due(_ alerts: [WeatherAlert], enabled: Bool, defers: Bool, seen: [String], now: Date) -> [WeatherAlert] {
        guard enabled, !defers else { return [] }
        var ids = Set(seen)
        return alerts.filter {
            ($0.severity == "Severe" || $0.severity == "Extreme") && $0.stands(at: now) && ids.insert($0.id).inserted
        }
    }

    // post hands warnings to the system, and returns the ones it took.
    static func post(_ due: [WeatherAlert], as request: (WeatherAlert) -> UNNotificationRequest) async -> [WeatherAlert] {
        var taken: [WeatherAlert] = []
        for a in due where (try? await UNUserNotificationCenter.current().add(request(a))) != nil { taken.append(a) }
        return taken
    }

    // remember adds posted ids to the ones remembered, the newest last.
    static func remember(_ ids: [String], in seen: [String]) -> [String] {
        Array((seen.filter { !ids.contains($0) } + ids).suffix(kept))
    }

    // watchRequest is the identifier the watch posts a warning under, its own so
    // that taking it back never touches the phone's.
    static func watchRequest(_ id: String) -> String { "watch-" + id }

    // content is a warning's notification.
    static func content(_ a: WeatherAlert, place: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = alertTitle(a.event, place: place)
        content.body = a.headline.isEmpty ? a.area : a.headline
        content.sound = .default
        return content
    }
}
