import SwiftUI

// DesignsView lists the complication designs the iPhone sent, each drawn
// from the watch's own forecast. Designs are made in the iPhone app. A watch
// face picks one when its complications are edited.
struct DesignsView: View {
    @EnvironmentObject private var store: WatchStore
    // designs are the saved designs as they stood when the list opened.
    private let designs = DesignStore.saved()

    var body: some View {
        List {
            if designs.isEmpty {
                Text("No designs yet. Make one in Skua on your iPhone, under Settings, Watch complications.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(designs) { d in
                VStack(alignment: .leading, spacing: 5) {
                    if let fc = store.forecast {
                        DesignPreview(design: d.design, fc: fc, date: Self.moment(fc), scale: Self.scale(d.design))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(d.name).font(.footnote.weight(.semibold))
                    Text("\(d.design.template.title), \(d.design.template.family.title.lowercased())")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("My designs")
    }

    // scale fits a rectangular or inline design to the list's width.
    private static func scale(_ design: Design) -> CGFloat {
        switch design.template.family {
        case .rectangular, .inline: 0.8
        default: 1
        }
    }

    // moment is the time the list draws at: now, or a debug capture's
    // recording at its own moment.
    private static func moment(_ fc: Forecast) -> Date {
        #if DEBUG
        if WatchStore.isFixture && !FixtureReplay.isOn { return fc.current.time }
        #endif
        return Date()
    }
}
