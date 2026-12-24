import AppKit
import SwiftUI

// MenuBarLabel is the menu bar item: the sky's symbol and the temperature.
struct MenuBarLabel: View {
    @ObservedObject private var store = MacController.shared.store

    var body: some View {
        if let c = store.forecast?.current {
            Label("\(f(c.tempC))°", systemImage: conditionSymbol(c.condition, night: !c.isDay))
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "bird.fill")
        }
    }
}

// MenuBarPanel drops down from the menu bar: the sky now, Bonxie's line, the
// next hours, and a way into the full window.
struct MenuBarPanel: View {
    // floating marks the copy in the mini window, which needs no button to
    // float itself.
    var floating = false
    @ObservedObject private var store = MacController.shared.store
    @ObservedObject private var style = MacController.shared.style
    @ObservedObject private var location = MacController.shared.location
    @Environment(\.openWindow) private var openWindow

    // placeless reports that Skua has nowhere to look and nothing on its way.
    private var placeless: Bool { store.coordinate == nil && !location.isLooking }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if placeless {
                Text("Choose a place in the Skua window")
                    .font(.system(size: 15, design: .serif))
                    .foregroundStyle(Theme.text)
                openButton
            } else {
                weather
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(Theme.ground)
    }

    // openButton brings the main window forward.
    private var openButton: some View {
        Button("Open Skua") {
            openWindow(id: MacScene.main)
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(.defaultAction)
    }

    // weather is the panel once there is a place, with its row of buttons.
    private var weather: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let fc = store.forecast {
                hero(fc)
                if let line = store.voice?.line {
                    unitText(line)
                        .font(.system(size: 15, design: .serif))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HeroFacts(forecast: fc)
                hours(fc)
            } else if store.failed {
                NoConnection(text: "No connection. Skua will try again on its own.") {
                    await MacController.shared.load()
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Divider()
            HStack {
                openButton
                Button {
                    Task { await MacController.shared.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh")
                if !floating {
                    Button {
                        openWindow(id: MacScene.mini)
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        Image(systemName: "pin")
                    }
                    .help("Keep this on top in its own window")
                }
                Spacer()
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Quit Skua")
            }
            .buttonStyle(.borderless)
        }
    }

    // hero is a short sky scene with the place, temperature, and conditions.
    private func hero(_ fc: Forecast) -> some View {
        let scene = SkyScene.from(condition: fc.current.condition, isDay: fc.current.isDay)
        return ZStack(alignment: .topLeading) {
            // A small sun or moon rides the gap between the temperature and
            // the conditions.
            HeroScene(
                scene: scene, dayFraction: fc.dayFraction,
                arcX: 0.52...0.62, arcY: 0.62, arcRise: 0.30, bodyScale: 0.55,
                cover: SkyCover.from(condition: fc.current.condition, percent: fc.current.cloudCover))
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.placeName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    HStack(spacing: 8) {
                        Image(systemName: conditionSymbol(fc.current.condition, night: !fc.current.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 24))
                        Text("\(f(fc.current.tempC))°")
                            .font(.system(size: 48, weight: .semibold, design: .serif))
                            .foregroundStyle(.white)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(fc.current.condition).fontWeight(.bold)
                    if let today = fc.daily.first {
                        Text("\(f(today.highC))° / \(f(today.lowC))°")
                    }
                    Text("Feels \(f(fc.current.apparentTempC))°")
                        .foregroundStyle(.white.opacity(0.85))
                }
                .font(.system(size: 12))
                .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.4), radius: 4)
            .padding(14)
        }
        .frame(height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // hours is the next six hours in a row.
    private func hours(_ fc: Forecast) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(fc.hourly.filter { $0.time > Date() }.prefix(6).enumerated()), id: \.offset) { _, h in
                VStack(spacing: 4) {
                    Text(h.time.placeHour)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.muted)
                    Image(systemName: conditionSymbol(h.condition, night: isNight(h.time, daily: fc.daily)))
                        .symbolRenderingMode(.multicolor)
                    Text("\(f(h.tempC))°")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }
}

// FloatingWindow lifts the window it sits in above other apps' windows, on
// every Space, and lets it be dragged from anywhere in its background.
struct FloatingWindow: NSViewRepresentable {
    // makeNSView returns the view that finds its window once placed in one.
    func makeNSView(context: Context) -> NSView { Finder() }

    // updateNSView has nothing to change.
    func updateNSView(_ view: NSView, context: Context) {}

    // Finder sets the window up when it joins one.
    final class Finder: NSView {
        // viewDidMoveToWindow raises the window to the floating level.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.level = .floating
            window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
            window.isMovableByWindowBackground = true
        }
    }
}
