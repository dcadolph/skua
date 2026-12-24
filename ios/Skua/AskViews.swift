import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// AskBoard carries the one ask on screen down to whichever page shows it, with
// what its buttons do.
struct AskBoard {
    // ask is the ask to show, nil for none.
    var ask: Ask?
    // act carries out a button.
    var act: @MainActor (AskAction) -> Void = { _ in }

    // place is the place card to show, nil when there is a place or one is on
    // its way.
    var place: PlaceCard? {
        guard case .place(let card) = ask else { return nil }
        return card
    }
}

// AskBoardKey is the environment slot the board travels in.
private struct AskBoardKey: EnvironmentKey {
    static let defaultValue = AskBoard()
}

extension EnvironmentValues {
    // asks is what Skua is asking for, nothing by default.
    var asks: AskBoard {
        get { self[AskBoardKey.self] }
        set { self[AskBoardKey.self] = newValue }
    }
}

// SystemSettings opens the device's own settings where a no can be changed.
@MainActor
enum SystemSettings {
    case location
    case alerts
    case calendar
    #if os(iOS)
    case activities
    #endif

    // open shows the settings page.
    func open() {
        #if os(iOS)
        let page = self == .alerts ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString
        if let url = URL(string: page) { UIApplication.shared.open(url) }
        #else
        let page = switch self {
        case .location: "com.apple.preference.security?Privacy_LocationServices"
        case .alerts: "com.apple.Notifications-Settings.extension"
        case .calendar: "com.apple.preference.security?Privacy_Calendars"
        }
        if let url = URL(string: "x-apple.systempreferences:" + page) { NSWorkspace.shared.open(url) }
        #endif
    }
}

// OpenSheets counts the sheets on screen, so an alert from the page under them
// waits. Raised at once, it would close the sheet and whatever was typed there.
@MainActor
final class OpenSheets: ObservableObject {
    // shared counts the app's own sheets.
    static let shared = OpenSheets()
    // open holds a mark for each sheet on screen.
    @Published private var open: Set<UUID> = []

    // add marks a sheet as open.
    func add(_ id: UUID) { open.insert(id) }

    // remove clears a sheet's mark once it has closed.
    func remove(_ id: UUID) { open.remove(id) }

    // shows reports whether a raised alert may show now.
    func shows(_ raised: Bool) -> Bool { raised && open.isEmpty }
}

// HoldsAlerts marks its content as an open sheet for as long as it is on screen.
private struct HoldsAlerts: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { OpenSheets.shared.add(id) }
            .onDisappear { OpenSheets.shared.remove(id) }
    }
}

extension View {
    // holdsAlerts goes on the content of every sheet, so the page's alerts wait
    // until it closes.
    func holdsAlerts() -> some View { modifier(HoldsAlerts()) }
}

// AskHost works out the one ask to show and hands it to the pages inside it.
// It also raises the alerts that say location is off, or that a tapped search
// for the device found nothing, each once no sheet is open.
struct AskHost: ViewModifier {
    @ObservedObject var store: WeatherStore
    @ObservedObject var location: LocationProvider
    @ObservedObject var alerts: AlertsAccess
    @ObservedObject var calendar: CalendarStore
    // choosePlace opens the place search.
    let choosePlace: () -> Void
    // sheets knows whether a sheet is open.
    @ObservedObject var sheets = OpenSheets.shared
    @AppStorage(AskFacts.alertsSkippedKey) private var alertsSkipped = false
    @AppStorage(AskFacts.calendarSkippedKey) private var calendarSkipped = false

    func body(content: Content) -> some View {
        content
            .environment(\.asks, AskBoard(ask: ask, act: act))
            .alert(PlaceCard.off.title, isPresented: waiting($location.offShown)) {
                Button(AskAction.openLocationSettings.label) { SystemSettings.location.open() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(PlaceCard.off.text)
            }
            .alert(PlaceCard.lost.title, isPresented: waiting($location.lostShown)) {
                Button(AskAction.tryAgain.label) { locate() }
                Button("OK", role: .cancel) { location.placeChosen() }
            } message: {
                Text("Still showing \(store.placeName).")
            }
    }

    // waiting is a raised alert that holds until no sheet is open.
    private func waiting(_ raised: Binding<Bool>) -> Binding<Bool> {
        Binding { sheets.shows(raised.wrappedValue) } set: { raised.wrappedValue = $0 }
    }

    // locate looks for the device because the person asked.
    private func locate() {
        location.request(hasPlace: store.coordinate != nil)
    }

    // ask is the ask for the state on screen, always none in a debug capture.
    private var ask: Ask? {
        guard !CaptureRun.isOn else { return nil }
        return AskFacts(
            hasPlace: store.coordinate != nil, hasForecast: store.forecast != nil, location: location.permission,
            finding: location.finding, alerts: alerts.permission, calendar: calendar.permission,
            alertsSkipped: alertsSkipped, calendarSkipped: calendarSkipped).ask
    }

    // act carries out a button.
    private func act(_ action: AskAction) {
        Haptics.tick()
        switch action {
        case .useLocation, .tryAgain: locate()
        case .choosePlace: choosePlace()
        case .openLocationSettings: SystemSettings.location.open()
        case .allowAlerts:
            Task {
                await alerts.ask()
                await store.postAlerts()
            }
        case .skipAlerts: alertsSkipped = true
        case .connectCalendar: calendar.request()
        case .skipCalendar: calendarSkipped = true
        }
    }
}

// PlaceGate shows the place card while Skua has nowhere to look, and its
// content otherwise.
struct PlaceGate<Content: View>: View {
    // brief shows the title and buttons alone.
    var brief = false
    @ViewBuilder let content: Content
    @Environment(\.asks) private var asks

    var body: some View {
        if let card = asks.place {
            PlaceAskCard(card: card, brief: brief)
        } else {
            content
        }
    }
}

// PlaceWait is the spinner under a page still waiting for its forecast, and
// nothing while the place card is up, since nothing is on its way.
struct PlaceWait: View {
    @Environment(\.asks) private var asks

    var body: some View {
        if asks.place == nil {
            ProgressView().tint(Theme.accent).padding(.top, 40)
        }
    }
}

// PlaceAskCard asks where Skua should look. After a no, or when no position
// comes, its words change in place.
struct PlaceAskCard: View {
    let card: PlaceCard
    // brief leaves out the picture and the line under the title.
    var brief = false
    @Environment(\.asks) private var asks
    // onTitle moves VoiceOver to the title when the words change.
    @AccessibilityFocusState private var onTitle: Bool

    var body: some View {
        GlassSection(title: nil) {
            VStack(alignment: .leading, spacing: 12) {
                if !brief {
                    Image("BonxieClear")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 160, height: 160)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
                Text(card.title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($onTitle)
                if !brief {
                    Text(card.text)
                        .font(.body)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                AskButtons(main: card.main, other: card.other)
            }
        }
        .onChange(of: card) { onTitle = true }
    }
}

// AlertsAsk is the card that offers alerts, drawn only when it is the ask.
struct AlertsAsk: View {
    @Environment(\.asks) private var asks

    var body: some View {
        if asks.ask == .alerts {
            GlassSection(title: nil) {
                AskWords(
                    title: "Want a heads-up?",
                    text: "Skua can tell you when rain is close, and in the US when a severe weather warning is out for where you are.")
                AskButtons(main: .allowAlerts, other: .skipAlerts)
            }
        }
    }
}

// CalendarAsk is the Flight Plan row that offers the calendar, drawn only when
// it is the ask.
struct CalendarAsk: View {
    @Environment(\.asks) private var asks

    var body: some View {
        if asks.ask == .calendar {
            VStack(alignment: .leading, spacing: 10) {
                AskWords(
                    title: "Put your own day in here",
                    text: "Skua checks the weather for each thing on your calendar. Your events never leave this device.")
                AskButtons(main: .connectCalendar, other: .skipCalendar)
            }
            .padding(.top, 8)
        }
    }
}

// AskWords is an ask's title and the line that says why.
private struct AskWords: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// AskButtons is an ask's two buttons, side by side, or stacked with the filled
// one first at the accessibility text sizes or where they would not fit.
struct AskButtons: View {
    // main is the filled button.
    let main: AskAction
    // other is the plain button.
    let other: AskAction
    @Environment(\.asks) private var asks
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    button(main, filled: true, wide: false).fixedSize()
                    button(other, filled: false, wide: false).fixedSize()
                }
                stacked
            }
        }
    }

    // stacked is the buttons one above the other at full width.
    private var stacked: some View {
        VStack(spacing: 10) {
            button(main, filled: true, wide: true)
            button(other, filled: false, wide: true)
        }
    }

    // button is one of the two.
    private func button(_ action: AskAction, filled: Bool, wide: Bool) -> some View {
        Button {
            asks.act(action)
        } label: {
            Text(action.label)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(filled ? Color.black : Theme.text)
                .frame(maxWidth: wide ? .infinity : nil, minHeight: 24)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(filled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.12)),
                            in: RoundedRectangle(cornerRadius: 22))
                .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}
