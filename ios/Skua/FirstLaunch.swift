import Foundation

// AskAction is what a button on one of Skua's asks does.
enum AskAction: Equatable {
    case useLocation
    case choosePlace
    case tryAgain
    case openLocationSettings
    case allowAlerts
    case skipAlerts
    case connectCalendar
    case skipCalendar

    // label is the button's words.
    var label: String {
        switch self {
        case .useLocation: "Use my location"
        case .choosePlace: "Choose a place"
        case .tryAgain: "Try again"
        case .openLocationSettings: "Open Settings"
        case .allowAlerts: "Turn on alerts"
        case .connectCalendar: "Connect calendar"
        case .skipAlerts, .skipCalendar: "Not now"
        }
    }
}

// PlaceCard is the card shown while Skua has no place to look.
enum PlaceCard: Equatable {
    // ask is the first question.
    case ask
    // off follows a no to location.
    case off
    // lost follows a yes with no position found.
    case lost

    // title is the card's headline, and the only words the small pages show.
    var title: String {
        switch self {
        case .ask: "Where should Skua look?"
        case .off: "Location is off for Skua"
        case .lost: "Skua can't find you yet"
        }
    }

    // text is the line under the title.
    var text: String {
        switch self {
        case .ask: "Skua can read the weather where you are, or anywhere you choose."
        case .off: "Choose a place, or turn location on in Settings."
        case .lost: "Choose a place for now, or try again."
        }
    }

    // main is the filled button.
    var main: AskAction { self == .ask ? .useLocation : .choosePlace }

    // other is the plain button.
    var other: AskAction {
        switch self {
        case .ask: .choosePlace
        case .off: .openLocationSettings
        case .lost: .tryAgain
        }
    }
}

// Ask is the one thing Skua is asking for on screen.
enum Ask: Equatable {
    case place(PlaceCard)
    case alerts
    case calendar
}

// Finding is how the search for the device's position is going.
enum Finding: Equatable {
    // idle means nothing is being looked for.
    case idle
    // looking means a position is on its way.
    case looking
    // lost means none came in time, or the request failed.
    case lost
}

// AskFacts is everything that decides what Skua asks for.
struct AskFacts: Equatable {
    // alertsSkippedKey stores a "Not now" to alerts on this device.
    static let alertsSkippedKey = "skua.ask.alertsSkipped"
    // calendarSkippedKey stores a "Not now" to the calendar on this device.
    static let calendarSkippedKey = "skua.ask.calendarSkipped"

    // hasPlace reports whether there is a place to show weather for.
    var hasPlace: Bool
    // hasForecast reports whether a forecast is on screen.
    var hasForecast: Bool
    // location is the system's answer for location.
    var location: Permission
    // finding is how the search for a position is going.
    var finding: Finding
    // alerts is the system's answer for notifications, nil until it is read.
    var alerts: Permission?
    // calendar is the system's answer for the calendar.
    var calendar: Permission
    // alertsSkipped reports a "Not now" to alerts.
    var alertsSkipped: Bool
    // calendarSkipped reports a "Not now" to the calendar.
    var calendarSkipped: Bool

    // ask is the one ask to show, nil for none: a place first, then alerts,
    // then the calendar. With location allowed and no position yet it is nil,
    // and the page waits.
    var ask: Ask? {
        guard hasPlace else {
            switch location {
            case .notAsked: return .place(.ask)
            case .refused: return .place(.off)
            case .allowed: return finding == .lost ? .place(.lost) : nil
            }
        }
        guard hasForecast, let alerts else { return nil }
        if location == .allowed, alerts == .notAsked, !alertsSkipped { return .alerts }
        if calendar == .notAsked, !calendarSkipped { return .calendar }
        return nil
    }
}

// AlertSwitch decides what an alert switch in Settings shows.
enum AlertSwitch {
    // shown reports On only when Skua's own setting is on and the system
    // allows everything the alert needs. An answer not yet read counts as no.
    static func shown(stored: Bool, needs: [Permission?]) -> Bool {
        stored && needs.allSatisfy { $0 == .allowed }
    }
}

// CountdownSwitch decides what the Rain countdown switch in Settings shows. The
// countdown follows only the phone's own location.
struct CountdownSwitch: Equatable {
    // Block is what keeps the countdown from running.
    enum Block: Equatable {
        // location means Skua may not read the phone's location.
        case location
        // activities means Live Activities are off for Skua.
        case activities

        // text is the line under the switch.
        var text: String {
            switch self {
            case .location: "The rain countdown needs your location."
            case .activities: "Live Activities are off for Skua in your device's settings."
            }
        }
    }

    // stored is Skua's own setting.
    let stored: Bool
    // location is the system's answer for location.
    let location: Permission
    // activities reports whether the system allows Skua's Live Activities.
    let activities: Bool

    // block is what to say is in the way, the location first, nil for nothing.
    var block: Block? {
        if location != .allowed { return .location }
        return activities ? nil : .activities
    }

    // shown reports whether the switch reads On.
    var shown: Bool { stored && block == nil }
}

// AlertsAccess is the system's answer for notifications, kept for the views.
@MainActor
final class AlertsAccess: ObservableObject {
    // permission is the last answer read, nil before the first read.
    @Published private(set) var permission: Permission?

    // read gets the answer without asking.
    private let read: () async -> Permission
    // prompt raises the system's question and returns the answer.
    private let prompt: () async -> Permission

    // init uses the system's own answer unless a test gives another.
    init(read: @escaping () async -> Permission = Permission.alerts,
         prompt: @escaping () async -> Permission = Permission.askAlerts) {
        self.read = read
        self.prompt = prompt
    }

    // refresh reads the answer again. It never asks. A debug capture reads as
    // allowed, so its pictures show the switches as they are set.
    func refresh() async {
        let now = CaptureRun.isOn ? .allowed : await read()
        if permission != now { permission = now }
    }

    // ask raises the system's question, which shows only the first time.
    func ask() async {
        permission = await prompt()
    }
}
