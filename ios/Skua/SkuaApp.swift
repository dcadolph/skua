import SwiftUI

// SkuaApp is the entry point. It also owns the background alert check.
@main
struct SkuaApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-SkuaShotPalette"), i + 1 < args.count {
            SharedStore.defaults.set(args[i + 1], forKey: Theme.themeKey)
            Theme.reload()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
        .backgroundTask(.appRefresh(Notifier.refreshTaskID)) {
            await Notifier.backgroundCheck()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                Notifier.scheduleRefresh(wake: RainActivityController.nextWake)
            }
        }
    }
}
