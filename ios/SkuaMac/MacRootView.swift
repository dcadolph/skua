import CoreLocation
import SwiftUI

// MacPage is one of the window's three views.
enum MacPage: String, CaseIterable, Identifiable {
    case forecast = "Forecast"
    case radar = "Radar"
    case bonxie = "Bonxie"

    var id: String { rawValue }

    // icon is the page's symbol in the toolbar picker.
    var icon: String {
        switch self {
        case .forecast: "cloud.sun.fill"
        case .radar: "dot.radiowaves.left.and.right"
        case .bonxie: "bird.fill"
        }
    }
}

// PlaceSelection is a sidebar row: the Mac's own position or a saved place.
enum PlaceSelection: Hashable {
    case here
    case saved(String)
}

// MacNavigation holds the window state the menu commands also drive.
@MainActor
final class MacNavigation: ObservableObject {
    // shared is the one navigation state for the main window and the menus.
    static let shared = MacNavigation()

    // page is the view in front.
    @Published var page: MacPage = .forecast
    // showPlaces opens the place search.
    @Published var showPlaces = false
    // showLayout opens the dashboard editor.
    @Published var showLayout = false
    // columns is whether the places pane shows. It starts as it was left,
    // folded away the first time, since the dashboard is the point.
    @Published var columns: NavigationSplitViewVisibility =
        UserDefaults.standard.bool(forKey: MacNavigation.paneKey) ? .all : .detailOnly {
        didSet { UserDefaults.standard.set(columns != .detailOnly, forKey: Self.paneKey) }
    }
    // paneKey stores whether the places pane was open.
    static let paneKey = "skua.mac.placesPane"
}

// MacRootView is the main window: places in the sidebar, the chosen view in
// the detail pane.
struct MacRootView: View {
    @ObservedObject private var nav = MacNavigation.shared
    @ObservedObject private var store = MacController.shared.store
    @ObservedObject private var places = MacController.shared.places
    @ObservedObject private var style = MacController.shared.style
    @AppStorage(VoiceChoice.key) private var level = VoiceChoice.standard
    // narrow is whether the detail pane is too tight for the page names, so
    // the switcher shows only icons and the place name keeps its room.
    @State private var narrow = false
    // hereWanted remembers a tap on Use My Location in the place search, acted
    // on once the search has closed, since it may raise an alert of its own.
    @State private var hereWanted = false
    private let controller = MacController.shared

    // narrowWidth is the detail width below which the switcher drops its names.
    private static let narrowWidth: CGFloat = 700

    var body: some View {
        NavigationSplitView(columnVisibility: $nav.columns) {
            sidebar
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 340)
        } detail: {
            detail
                .overlay(alignment: .leading) { sidebarHandle }
                .onGeometryChange(for: Bool.self) {
                    $0.size.width < Self.narrowWidth
                } action: { narrow = $0 }
        }
        .navigationTitle(store.placeName.isEmpty ? "Skua" : store.placeName)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .modifier(AskHost(
            store: store, location: controller.location, alerts: controller.alerts, calendar: controller.calendar,
            choosePlace: { nav.showPlaces = true }))
        .sheet(isPresented: $nav.showPlaces) {
            if hereWanted {
                hereWanted = false
                controller.showMyLocation()
            }
        } content: {
            MacPlaceSheet(places: places) { coord, name in
                controller.pick(coord, name: name)
            } onMyLocation: {
                hereWanted = true
            }
            .holdsAlerts()
        }
        .sheet(isPresented: $nav.showLayout) {
            LayoutSheet(layout: controller.layout)
                .frame(minWidth: 520, minHeight: 620)
                .holdsAlerts()
        }
        .preferredColorScheme(Theme.pageScheme)
        .onChange(of: level) { _ in
            Task { await controller.reloadVoice() }
        }
    }

    // sidebarHandle is the tab on the detail pane's left edge that folds the
    // places away and brings them back.
    private var sidebarHandle: some View {
        let open = nav.columns != .detailOnly
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                nav.columns = open ? .detailOnly : .all
            }
        } label: {
            Image(systemName: open ? "chevron.left" : "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.isLight ? Theme.pageText.opacity(0.8) : .white.opacity(0.8))
                .frame(width: 16, height: 52)
                .background(.ultraThinMaterial, in: UnevenRoundedRectangle(
                    bottomTrailingRadius: 8, topTrailingRadius: 8))
                .overlay(UnevenRoundedRectangle(bottomTrailingRadius: 8, topTrailingRadius: 8)
                    .stroke((Theme.isLight ? Color.black : Color.white).opacity(0.12), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(open ? "Hide places (Control Command S)" : "Show places (Control Command S)")
    }

    // subtitle is the sky right now, under the place name in the title bar.
    private var subtitle: String {
        guard let c = store.forecast?.current else { return "" }
        return "\(f(c.tempC))° · \(c.condition)"
    }

    // selection maps the sidebar to the store's current place, and switching
    // rows loads the new place.
    private var selection: Binding<PlaceSelection?> {
        Binding {
            if store.isDeviceFix { return .here }
            return places.places.first { store.isShowing($0) }.map { .saved($0.id) }
        } set: { value in
            switch value {
            case .here:
                controller.showMyLocation()
            case .saved(let id):
                if let p = places.places.first(where: { $0.id == id }) {
                    controller.show(p)
                }
            case nil:
                break
            }
        }
    }

    // sidebar is the places pane, wired to the window's place selection.
    private var sidebar: some View {
        PlacesPane(selection: selection)
    }

    // detail shows the page in front over the live sky.
    @ViewBuilder
    private var detail: some View {
        switch nav.page {
        case .forecast:
            MacForecastView()
        case .radar:
            RadarPane(store: store)
        case .bonxie:
            ZStack {
                if Theme.isLight {
                    Theme.page.ignoresSafeArea()
                } else {
                    SkyView(scene: skyScene, glow: Theme.glow)
                        .ignoresSafeArea()
                }
                SkuaTab(store: store, level: $level, contentWidth: 760, band: skyScene)
            }
            .id(style.token)
        }
    }

    // skyScene follows the present conditions.
    private var skyScene: SkyScene {
        guard let c = store.forecast?.current else { return .clear() }
        return SkyScene.from(condition: c.condition, isDay: c.isDay)
    }

    // pagePicker switches between the window's pages.
    private var pagePicker: some View {
        Picker("View", selection: $nav.page) {
            ForEach(MacPage.allCases) { page in
                Label(page.rawValue, systemImage: page.icon).tag(page)
            }
        }
        .pickerStyle(.segmented)
        .help("Forecast, Radar, or Bonxie")
    }

    // toolbar holds the page switcher, adding a place, voice, and the cards menu.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if narrow {
                pagePicker
                    .labelStyle(.iconOnly)
                    .frame(width: 132)
            } else {
                pagePicker
                    .labelStyle(.titleOnly)
                    .frame(width: 280)
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                nav.showPlaces = true
            } label: {
                Label("Add Place", systemImage: "plus")
            }
            .help("Add a place (Command N)")
            Menu {
                ForEach(VoiceChoice.all, id: \.self) { l in
                    Toggle(l.capitalized, isOn: Binding(get: { level == l }, set: { if $0 { level = l } }))
                }
            } label: {
                Label("Personality", systemImage: "theatermasks.fill")
            }
            .help("Choose Bonxie's voice")
            CardsMenu()
        }
    }
}
