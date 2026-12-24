import CoreLocation
import UserNotifications

// Permission is the system's answer for one thing Skua asks for: location,
// alerts, or the calendar.
enum Permission: Equatable, Sendable {
    // notAsked means the system has never put the question.
    case notAsked
    // allowed means Skua may use it.
    case allowed
    // refused means the person said no, or the device does not permit it.
    case refused

    // init reads the location answer.
    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notAsked
        case .denied, .restricted: self = .refused
        default: self = .allowed
        }
    }

    // init reads the notifications answer.
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notAsked
        case .denied: self = .refused
        default: self = .allowed
        }
    }

    // alerts reads whether Skua may post notifications. It never asks.
    static func alerts() async -> Permission {
        Permission(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    // askAlerts raises the system's notification question, which shows only
    // the first time, and returns the answer.
    static func askAlerts() async -> Permission {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return await alerts()
    }
}
