import SwiftUI

// SkuaWatchApp is the watch app's entry point. It also owns the scheduled
// background refresh that keeps the complications and the rain alert current.
@main
struct SkuaWatchApp: App {
    // store holds the watch's place and forecast.
    @StateObject private var store = WatchStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environmentObject(store)
                .task { await store.refresh() }
                // Alerts wait for the first forecast, which comes after the
                // location question.
                .onChange(of: store.refreshed && store.forecast != nil, initial: true) { _, shown in
                    if shown, !WatchStore.isFixture { Task { await store.requestAlerts() } }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await store.refresh() }
                    }
                }
        }
        .backgroundTask(.appRefresh(WatchStore.refreshID)) {
            await store.refresh(force: true)
            await WatchStore.warning?.value
        }
        .backgroundTask(.watchConnectivity) {
            await Self.drainPhone()
        }
    }
}

extension SkuaWatchApp {
    // drainPhone keeps a background wake open while the phone's queued data
    // arrives, so a pushed forecast reaches the complications before the
    // watch sleeps again. It gives up after twenty seconds.
    @MainActor
    static func drainPhone() async {
        WatchLink.shared.start()
        for _ in 0..<20 where WatchLink.shared.pending {
            try? await Task.sleep(for: .seconds(1))
        }
        await WatchLink.alerting?.value
        await WatchStore.warning?.value
    }
}

// WatchRoot pages vertically through Now, the next hour's rain when any falls,
// the next 24 hours, and ten days. A tap on a complication opens the page its
// link names, over anything pushed on top.
struct WatchRoot: View {
    // settingsPath is the settings screen's place in the path.
    static let settingsPath = "settings"
    // warningsPath is the Warnings page's place in the path.
    static let warningsPath = "warnings"

    @EnvironmentObject private var store: WatchStore
    // warnings are the official warnings for the place shown.
    @ObservedObject private var warnings = WatchWarnings.shared
    // page is the page on screen: 0 Now, 1 Rain, 2 Hours, 3 Ten days.
    @State private var page = WatchStore.startPage
    // path is what is pushed over the pages, emptied when a link opens.
    @State private var path = WatchStore.startPath
    // pending is a link that came before the first forecast, opened once it lands.
    @State private var pending = WatchStore.startLink

    var body: some View {
        NavigationStack(path: $path) {
            if let gallery = WatchStore.galleryPage, store.refreshed, let stored = WatchCache.load() {
                #if DEBUG
                if gallery == "settings" {
                    SettingsView()
                } else {
                    Gallery(stored: stored, key: gallery)
                }
                #endif
            } else if let fc = store.forecast {
                TabView(selection: $page) {
                    NowPage(fc: fc, place: store.place, warnings: warnings.standing, unchecked: warnings.unchecked,
                            again: store.again)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                NavigationLink(value: Self.settingsPath) {
                                    Image(systemName: "gearshape")
                                }
                                .accessibilityLabel("Settings")
                            }
                        }
                        .tag(0)
                    if Nowcast.hasPrecip(fc) {
                        RainPage(fc: fc).tag(1)
                    }
                    HoursPage(fc: fc).tag(2)
                    DaysPage(fc: fc).tag(3)
                }
                .tabViewStyle(.verticalPage)
                .navigationDestination(for: String.self) { to in
                    if to == Self.warningsPath { WarningsPage(warnings: warnings, again: store.again) } else { SettingsView() }
                }
                .onAppear { openPending(fc) }
                .onChange(of: store.refreshed) { _, done in if done { openPending(fc) } }
            } else if store.placeless {
                Text("Choose a place on your iPhone, or turn on location for Skua.")
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            } else if store.failed {
                VStack(spacing: 8) {
                    Image(systemName: "cloud.slash")
                        .font(.title2)
                        .foregroundStyle(Theme.muted)
                    Text("No weather yet.")
                    Button("Try again") { Task { await store.refresh(force: true, byHand: true) } }
                }
            } else {
                ProgressView()
            }
        }
        .onOpenURL { url in
            guard let target = WatchRoute.parse(url) else { return }
            pending = target
            if let fc = store.forecast { openPending(fc) }
        }
    }

    // openPending turns to the page a waiting link names, or its fallback
    // when that page is not shown, and closes anything pushed over it. A
    // link that fell back before the first refresh of the launch waits for
    // it, since the fresh forecast may show the rain page.
    private func openPending(_ fc: Forecast) {
        guard let target = pending else { return }
        path = []
        let landing = WatchRoute.landing(target, rainShown: Nowcast.hasPrecip(fc))
        page = landing.rawValue
        if landing == target.page || store.refreshed { pending = nil }
    }
}
