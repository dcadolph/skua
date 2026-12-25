import SwiftUI

// CheckAgain is a refresh the person asked for: the forecast and the warnings
// together, past every limit, one at a time.
@MainActor
final class CheckAgain: ObservableObject {
    // Refresh fetches the forecast and the warnings, even when they are fresh
    // when force is set, and past the limit on asking when byHand is.
    typealias Refresh = (_ force: Bool, _ byHand: Bool) async -> Void

    // running reports that a check is on its way.
    @Published private(set) var running = false
    // refresh does the fetching.
    private let refresh: Refresh

    // init checks with refresh. A capture given -SkuaWatchChecking shows a
    // check on its way.
    init(refresh: @escaping Refresh) {
        self.refresh = refresh
        #if DEBUG
        running = UserDefaults.standard.bool(forKey: "SkuaWatchChecking")
        #endif
    }

    // tap checks again, and does nothing while a check is on its way.
    func tap() async {
        guard !running else { return }
        running = true
        defer { running = false }
        await refresh(true, true)
    }
}

// CheckMark follows a check's words: a clockwise arrow, or a spinner in the
// arrow's place while the check runs, so the line keeps its size.
struct CheckMark: View {
    // running reports that a check is on its way.
    let running: Bool

    var body: some View {
        Image(systemName: "arrow.clockwise")
            .imageScale(.small)
            .opacity(running ? 0 : 1)
            .overlay {
                if running { ProgressView().controlSize(.mini).fixedSize() }
            }
    }
}

// CheckLine is the foot of the Now page: that the last check for warnings
// failed, and how old the data is, as one button that checks again.
struct CheckLine: View {
    // above and below are how far the button reaches past its words, so one line
    // is at least 44 points tall. The page takes no taps lower than below.
    static let above: CGFloat = 24
    static let below: CGFloat = 8
    // fc is the forecast whose age is shown.
    let fc: Forecast
    // unchecked reports that the last check for warnings failed.
    let unchecked: Bool
    // aged keeps the age of the data, which a crowded page gives up.
    let aged: Bool
    // again is the check the button runs.
    @ObservedObject var again: CheckAgain

    var body: some View {
        if unchecked || aged {
            TimelineView(.everyMinute) { ctx in
                Button { Task { await again.tap() } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        if unchecked, aged { UncheckedLine() }
                        HStack(alignment: .lastTextBaseline, spacing: 3) {
                            if aged { AgeLine(fc: fc) } else { UncheckedLine() }
                            CheckMark(running: again.running)
                                .font(.caption2)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.top, Self.above)
                    .padding(.bottom, Self.below)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -Self.above)
                .padding(.bottom, -Self.below)
                .accessibilityLabel(Self.spoken(fc, unchecked: unchecked, aged: aged, now: ctx.date))
                .accessibilityValue(again.running ? "Checking" : "")
            }
        }
    }

    // spoken is the button as VoiceOver reads it, like "As of 6:45 PM. Check again."
    static func spoken(_ fc: Forecast, unchecked: Bool, aged: Bool, now: Date) -> String {
        var words: [String] = []
        if unchecked { words.append(UncheckedLine.words) }
        if aged { words.append(AgeLine.words(fc, now: now)) }
        return (words + ["Check again"]).map { $0 + "." }.joined(separator: " ")
    }
}
