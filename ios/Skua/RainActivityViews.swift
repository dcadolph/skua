#if os(iOS)
import SwiftUI

// RainCountdown is the running minutes and seconds to a state's target, which
// the system ticks on its own with no update from the app. Once the activity
// is stale it reads "now".
struct RainCountdown: View {
    // state is the countdown shown.
    let state: RainActivity.State
    // stale reports whether the target has passed with no fresh forecast.
    let stale: Bool
    // size is the digits' point size.
    var size: CGFloat = 34
    // still is the moment a still picture of the countdown is drawn at, nil
    // for the live countdown.
    @Environment(\.rainStill) private var still

    var body: some View {
        Group {
            if stale || state.target <= (still ?? Date()) {
                Text("now")
            } else if let still {
                let secs = Int(state.target.timeIntervalSince(still))
                Text(String(format: "%d:%02d", secs / 60, secs % 60))
            } else {
                Text(timerInterval: Date()...state.target, countsDown: true, showsHours: false)
            }
        }
        .font(.system(size: size, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
}

// RainStillKey carries the moment a still picture of the countdown is drawn
// at, for pictures drawn off screen, where a ticking timer never settles.
private struct RainStillKey: EnvironmentKey {
    // defaultValue is nil: the live countdown.
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    // rainStill is the moment a still countdown is drawn at, nil for live.
    var rainStill: Date? {
        get { self[RainStillKey.self] }
        set { self[RainStillKey.self] = newValue }
    }
}

// RainHourBar draws the hour the activity covers, from when its forecast was
// read, with the rain marked in blue and clock times under it. It is drawn
// once per forecast and does not move on its own.
struct RainHourBar: View {
    // state is the countdown shown.
    let state: RainActivity.State
    // labels reports whether the clock times show under the bar.
    var labels = true

    var body: some View {
        let from = state.asOf
        let wet = (state.phase == .starts ? state.target : from, state.stop ?? from.addingTimeInterval(3600))
        VStack(spacing: 3) {
            GeometryReader { geo in
                let w = geo.size.width
                let x0 = CGFloat(max(0, min(1, wet.0.timeIntervalSince(from) / 3600))) * w
                let x1 = CGFloat(max(0, min(1, wet.1.timeIntervalSince(from) / 3600))) * w
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule().fill(Theme.rain).frame(width: max(6, x1 - x0)).offset(x: x0)
                }
            }
            .frame(height: 6)
            if labels {
                HStack {
                    Text(from.placeTime)
                    Spacer()
                    Text(from.addingTimeInterval(1800).placeTime)
                    Spacer()
                    Text(from.addingTimeInterval(3600).placeTime)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
        }
    }
}

// RainLockView is the activity on the Lock Screen and in the banner: the
// place, what is coming and when, the countdown, and the hour bar.
struct RainLockView: View {
    // place is the place's name.
    let place: String
    // state is the countdown shown.
    let state: RainActivity.State
    // stale reports whether the target has passed with no fresh forecast.
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: state.symbol)
                    .font(.system(size: 24))
                    .symbolRenderingMode(.multicolor)
                    .frame(width: 32)
                Text(stale ? staleTitle : title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if !stale {
                    RainCountdown(state: state, stale: stale, size: 30)
                        .foregroundStyle(Theme.rain)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Text(stale ? "Open Skua for the latest." : state.detail)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            RainHourBar(state: state)
            HStack(spacing: 4) {
                Image(systemName: "location.fill").font(.system(size: 9, weight: .bold))
                Text(place).font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("Skua minute forecast").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(Theme.accent)
        }
        .padding(16)
    }

    // title is the headline before the countdown.
    private var title: String {
        switch state.phase {
        case .starts: return "\(state.word) starting"
        case .stops: return "\(state.word) stopping"
        }
    }

    // staleTitle is the headline once the countdown has run out.
    private var staleTitle: String {
        switch state.phase {
        case .starts: return "\(state.word) due now"
        case .stops: return "\(state.word) should be ending"
        }
    }
}

// RainSmallView is the activity in the watch Smart Stack and other small
// spots: the symbol, the countdown, and one line.
struct RainSmallView: View {
    // state is the countdown shown.
    let state: RainActivity.State
    // stale reports whether the target has passed with no fresh forecast.
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: state.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 18))
                Text(state.phase == .starts ? "\(state.word) in" : "\(state.word) ends in")
                    .font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 2)
                RainCountdown(state: state, stale: stale, size: 20)
                    .foregroundStyle(Theme.rain)
                    .lineLimit(1)
                    .fixedSize()
            }
            RainHourBar(state: state, labels: false)
            Text(stale ? "Open Skua for the latest." : state.detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(10)
    }
}

// RainIslandParts are the Dynamic Island's pieces, kept here so the gallery
// can draw them beside the real thing.
enum RainIslandParts {
    // leading is the compact leading side: the symbol.
    static func leading(_ s: RainActivity.State) -> some View {
        Image(systemName: s.symbol)
            .symbolRenderingMode(.multicolor)
    }

    // trailing is the compact trailing side: the countdown.
    static func trailing(_ s: RainActivity.State, stale: Bool) -> some View {
        RainCountdown(state: s, stale: stale, size: 15)
            .foregroundStyle(Theme.rain)
            .lineLimit(1)
            .frame(maxWidth: 52)
    }

    // minimal is the one symbol shown when another activity shares the
    // island.
    static func minimal(_ s: RainActivity.State) -> some View {
        Image(systemName: s.symbol)
            .symbolRenderingMode(.multicolor)
    }

    // expandedLeading is the long press view's left: the symbol and what falls.
    static func expandedLeading(_ s: RainActivity.State) -> some View {
        HStack(spacing: 6) {
            Image(systemName: s.symbol).symbolRenderingMode(.multicolor).font(.system(size: 22))
            Text(s.phase == .starts ? "\(s.word) in" : "Ends in")
                .font(.system(size: 15, weight: .semibold))
        }
        .padding(.leading, 4)
    }

    // expandedTrailing is the long press view's right: the countdown.
    static func expandedTrailing(_ s: RainActivity.State, stale: Bool) -> some View {
        RainCountdown(state: s, stale: stale, size: 26)
            .foregroundStyle(Theme.rain)
            .lineLimit(1)
            .fixedSize()
            .padding(.trailing, 4)
    }

    // expandedBottom is the long press view's lower part: the times, the hour
    // bar, and the place.
    static func expandedBottom(_ s: RainActivity.State, place: String, stale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(stale ? "Open Skua for the latest." : s.detail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            RainHourBar(state: s)
            HStack(spacing: 4) {
                Image(systemName: "location.fill").font(.system(size: 9, weight: .bold))
                Text(place).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 4)
    }
}
#endif
