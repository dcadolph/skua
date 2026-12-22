import XCTest

@testable import Skua

// VoiceChoiceTests checks that a stored voice no longer on offer, such as a
// retired adult voice, falls back to Bonxie instead of leaving the picker blank.
final class VoiceChoiceTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "VoiceChoiceTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testResolveKeepsVoicesOnOffer() {
        for voice in VoiceChoice.all {
            XCTAssertEqual(VoiceChoice.resolve(voice), voice)
        }
    }

    func testResolveFallsBackToBonxie() {
        for value in ["salty", "feral", "", "Bonxie", nil] as [String?] {
            XCTAssertEqual(VoiceChoice.resolve(value), VoiceChoice.standard, "\(String(describing: value))")
        }
    }

    func testRepairRewritesRetiredVoice() {
        for retired in ["salty", "feral"] {
            defaults.set(retired, forKey: VoiceChoice.key)
            VoiceChoice.repair(defaults)
            XCTAssertEqual(defaults.string(forKey: VoiceChoice.key), VoiceChoice.standard)
        }
    }

    func testRepairLeavesValidChoiceAlone() {
        defaults.set("plain", forKey: VoiceChoice.key)
        VoiceChoice.repair(defaults)
        XCTAssertEqual(defaults.string(forKey: VoiceChoice.key), "plain")
    }

    func testRepairLeavesMissingValueMissing() {
        VoiceChoice.repair(defaults)
        XCTAssertNil(defaults.string(forKey: VoiceChoice.key))
    }
}
