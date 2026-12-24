import AppKit
import SwiftUI

// MacEntry starts the Mac app, or makes one rain log record and exits
// without any window when launched for that.
@main
enum MacEntry {
    // main picks the run.
    @MainActor
    static func main() {
        if RainLog.wanted { RainLog.runAndExit() }
        SkuaMacApp.main()
    }
}

// SkuaMacApp is the Mac app: the main window, Settings, and the menu bar item.
struct SkuaMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Skua", id: MacScene.main) {
            MacRootView()
                .frame(minWidth: 860, minHeight: 640)
        }
        .defaultSize(width: 1320, height: 900)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            SkuaCommands()
        }

        Settings {
            SettingsSheet(
                style: MacController.shared.style,
                forecastSource: MacController.shared.store.forecast?.source,
                location: MacController.shared.location,
                alerts: MacController.shared.alerts,
                calendar: MacController.shared.calendar
            ) {
                Task { await MacController.shared.load() }
            }
            .frame(width: 520, height: 680)
        }

        Window("Skua Mini", id: MacScene.mini) {
            MenuBarPanel(floating: true)
                .preferredColorScheme(.dark)
                .background(FloatingWindow())
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.topTrailing)

        MenuBarExtra(isInserted: .constant(Self.showsMenuBar)) {
            MenuBarPanel()
                .preferredColorScheme(.dark)
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
    }

    // showsMenuBar is false for debug capture runs, so a capture never adds a
    // second Skua item beside the installed app's.
    private static var showsMenuBar: Bool {
        #if DEBUG
        return !SnapshotMode.isOn && !SnapshotMode.windowShotOn && !RainScan.isOn
        #else
        return true
        #endif
    }
}

// MacScene names the app's scenes.
enum MacScene {
    // main is the dashboard window.
    static let main = "main"
    // mini is the small window that floats above other apps.
    static let mini = "mini"
}

// AppDelegate starts loading at launch and keeps the app alive in the menu bar
// after the window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    // applicationDidFinishLaunching starts the controller.
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            #if DEBUG
            if SnapshotMode.isOn {
                SnapshotMode.run()
                return
            }
            if RainScan.isOn {
                RainScan.run()
                return
            }
            if SnapshotMode.windowShotOn {
                SnapshotMode.runWindowShot()
                return
            }
            #endif
            MacController.shared.start()
        }
    }

    // applicationShouldTerminateAfterLastWindowClosed keeps the menu bar item
    // running with the window closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// SkuaCommands is the Weather menu: refresh, views, and places.
struct SkuaCommands: Commands {
    @ObservedObject private var places = MacController.shared.places
    @Environment(\.openWindow) private var openWindow

    // controller is the shared one, told how to open the main window for an
    // alert these commands may lead to.
    private var controller: MacController {
        let shared = MacController.shared
        shared.openMain = { openWindow(id: MacScene.main) }
        return shared
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Place…") {
                MacNavigation.shared.showPlaces = true
            }
            .keyboardShortcut("n")
        }
        CommandMenu("Weather") {
            Button("Refresh") {
                Task { await MacController.shared.load() }
            }
            .keyboardShortcut("r")
            Divider()
            ForEach(Array(MacPage.allCases.enumerated()), id: \.element) { i, page in
                Button(page.rawValue) {
                    MacNavigation.shared.page = page
                }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
            }
            Divider()
            Button("My Location") {
                controller.showMyLocation()
            }
            .keyboardShortcut("0")
            ForEach(Array(places.places.prefix(9).enumerated()), id: \.element.id) { i, p in
                Button(p.name) {
                    MacController.shared.show(p)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Button("Previous Place") {
                controller.step(by: -1)
            }
            .keyboardShortcut("[")
            Button("Next Place") {
                controller.step(by: 1)
            }
            .keyboardShortcut("]")
            Divider()
            Button("Customize Dashboard…") {
                MacNavigation.shared.showLayout = true
            }
            .keyboardShortcut("k")
            Button("Mini Window") {
                openWindow(id: MacScene.mini)
            }
            .keyboardShortcut("m", modifiers: [.command, .option])
        }
    }
}
