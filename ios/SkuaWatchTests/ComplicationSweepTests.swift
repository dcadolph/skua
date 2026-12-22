import XCTest

@testable import SkuaWatch

// ComplicationSweepTests draws every complication sheet for every scenario
// at the smallest and the largest case size, into the folder named by
// SKUA_SWEEP_DIR, for a person to look over. Without it the sweep is
// skipped.
final class ComplicationSweepTests: XCTestCase {
    // testSweep writes the sheets.
    @MainActor
    func testSweep() throws {
        guard let path = ProcessInfo.processInfo.environment["SKUA_SWEEP_DIR"], !path.isEmpty else {
            throw XCTSkip("Set SKUA_SWEEP_DIR to draw the sheets.")
        }
        let root = URL(fileURLWithPath: path)
        let keepUnits = SharedStore.defaults.object(forKey: "skua.imperial")
        let keepZone = PlaceClock.zone
        defer {
            SharedStore.defaults.set(keepUnits, forKey: "skua.imperial")
            PlaceClock.zone = keepZone
            CaseSize.sheet = CaseSize.large
            GallerySheets.out = nil
        }
        for s in Scenarios.all {
            SharedStore.defaults.set(s.imperial, forKey: "skua.imperial")
            PlaceClock.zone = s.stored.flatMap { TimeZone(identifier: $0.zone) } ?? TimeZone(identifier: "UTC")!
            for size in [CaseSize.all[0], CaseSize.large] {
                let dir = root.appendingPathComponent(s.name).appendingPathComponent(size.name)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                CaseSize.sheet = size
                GallerySheets.out = dir
                let n = GallerySheets.writeAll(s.entry)
                XCTAssertGreaterThan(n, 20, "\(s.name) \(size.name): only \(n) sheets")
            }
        }
    }
}
