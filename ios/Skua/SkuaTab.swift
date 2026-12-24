import SwiftUI

// VoiceChoice names the skua's voices and the keys that store the pick.
enum VoiceChoice {
    // key is the UserDefaults key for the chosen voice.
    static let key = "skua.voice"
    // standard is Bonxie, the house voice.
    static let standard = "bonxie"
    // all are the voices on offer.
    static let all = ["bonxie", "plain"]

    // resolve returns a stored voice when it is still on offer, and the house
    // voice for anything else, such as a retired voice or no value at all.
    static func resolve(_ value: String?) -> String {
        guard let value, all.contains(value) else { return standard }
        return value
    }

    // repair rewrites a stored voice that is no longer on offer to the house
    // voice, so the picker always shows a choice. Run it after anything that
    // can write the key, including settings arriving from iCloud.
    static func repair(_ defaults: UserDefaults = .standard) {
        guard let value = defaults.string(forKey: key), resolve(value) != value else { return }
        defaults.set(standard, forKey: key)
    }
}

// SkuaTab is the bird's own page: the mascot, its voice, your voice setting,
// and the high scores and statistics you have racked up together.
struct SkuaTab: View {
    @ObservedObject var store: WeatherStore
    @Binding var level: String
    // contentWidth caps the column on a wide window. The scroll view itself
    // still spans the pane, so its edge under the toolbar runs full width.
    var contentWidth: CGFloat? = nil
    // band is the sky drawn as an ink band behind the bird on a light page,
    // nil for none.
    var band: SkyScene? = nil
    @State private var bounce = false
    // pageWidth is the scroll view's width, which the band reaches across.
    @State private var pageWidth: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                bird
                    .frame(maxWidth: .infinity)
                    .background(alignment: .bottom) {
                        if let band {
                            SkyBand(scene: band, bleed: bandBleed, gap: 16)
                        }
                    }
                PlaceGate(brief: true) { bubble }
                personality
                stolenGoods
                statistics
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)
            .padding(.bottom, 100)
            .frame(maxWidth: contentWidth)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
    }

    // bandBleed is how far the band reaches past the column on each side to
    // span the page: the column's side padding plus any room a capped column
    // leaves.
    private var bandBleed: CGFloat {
        let column = min(pageWidth, contentWidth ?? pageWidth)
        return 16 + max(0, pageWidth - column) / 2
    }

    // bird is the mascot, with a small hop on tap.
    private var bird: some View {
        Button {
            Haptics.tick()
            bounce.toggle()
        } label: {
            Group {
                if let art = store.bonxieArt {
                    Image(art)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                        .accessibilityLabel("Bonxie dressed for the weather")
                } else {
                    Image(systemName: "bird.fill")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .frame(width: 128, height: 128)
                        .background(Theme.accent, in: Circle())
                }
            }
            .scaleEffect(bounce ? 1.06 : 1.0)
                .animation(.spring(response: 0.25, dampingFraction: 0.45), value: bounce)
        }
        .buttonStyle(.plain)
    }

    // bubble is the skua speaking its current line.
    private var bubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let v = store.voice {
                unitText(v.line)
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(Theme.text)
                if !v.briefing.isEmpty {
                    Text(v.briefing)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                if !store.warningActive, let correction = store.correction {
                    Text(correction)
                        .font(.subheadline.italic())
                        .foregroundStyle(Theme.accent)
                }
            } else {
                Text("The bird is thinking...")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            Text(level == VoiceChoice.standard ? "Bonxie, from the field notebook" : "Skua, feeling \(level)")
                .font(.caption)
                .foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            if Theme.isLight {
                RoundedRectangle(cornerRadius: 20).fill(Theme.surface)
            } else {
                RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.accent.opacity(0.35), lineWidth: 1)
        )
    }

    // personality picks the voice.
    private var personality: some View {
        GlassSection(title: "Personality", icon: "theatermasks.fill", tint: Theme.accent) {
            Picker("Voice", selection: $level) {
                ForEach(VoiceChoice.all, id: \.self) { Text($0.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            Text("Bonxie keeps the field notebook: a retired seabird biologist who notices what changed. Plain is just the forecast.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }

    // stolenGoods is the record extremes the bird has snatched, because skuas
    // steal for a living.
    private var stolenGoods: some View {
        GlassSection(title: "Stolen goods", icon: "bag.fill", tint: Theme.yellow) {
            Text("Skuas steal. These records are yours now.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
            VStack(spacing: 12) {
                scoreRow("Hottest heist", Stats.hottest.map { "\(Int($0))°" } ?? "—", "thermometer.sun.fill", Theme.warn)
                scoreRow("Coldest catch", Stats.coldest.map { "\(Int($0))°" } ?? "—", "thermometer.snowflake", Theme.blue)
                scoreRow("Fiercest gust nabbed", Stats.biggestGust > 0 ? "\(Int(Stats.biggestGust)) \(unitSpeed())" : "—", "wind", Theme.green)
                scoreRow("Harshest sun swiped", Stats.highestUV > 0 ? String(format: "%.0f", Stats.highestUV) : "—", "sun.max.fill", Theme.yellow)
            }
        }
    }

    // statistics is the lifetime usage ledger.
    private var statistics: some View {
        GlassSection(title: "Statistics", icon: "chart.bar.fill", tint: Theme.muted) {
            VStack(spacing: 12) {
                scoreRow("First flight", Stats.firstUse?.formatted(date: .abbreviated, time: .omitted) ?? "—", "calendar", Theme.accent)
                scoreRow("Days used", "\(Stats.daysUsed)", "clock.fill", Theme.muted)
                scoreRow("Forecasts fetched", "\(Stats.fetches)", "arrow.triangle.2.circlepath", Theme.muted)
                scoreRow("Cities visited", "\(Stats.cities)", "map.fill", Theme.muted)
            }
        }
    }

    // scoreRow is one labeled record line.
    private func scoreRow(_ label: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 7))
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
            Spacer()
            unitText(value)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .font(.system(.subheadline, design: .monospaced))
        }
    }

    // footer credits the product.
    private var footer: some View {
        VStack(spacing: 2) {
            Text("Skua \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                .font(.caption)
                .foregroundStyle(Theme.pageMuted)
            Text("Your fowl-weather friend")
                .font(.system(.caption, design: .serif))
                .foregroundStyle(Theme.pageMuted)
        }
        .padding(.top, 6)
    }
}
