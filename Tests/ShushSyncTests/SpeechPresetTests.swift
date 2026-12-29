import XCTest
@testable import Shush

final class SpeechPresetTests: XCTestCase {
    func testEachPresetMatchesItself() {
        for preset in SpeechPreset.allCases {
            XCTAssertEqual(SpeechPreset.matching(preset.values), preset)
        }
    }

    func testOnlyAccurateWaitsForAICleanup() {
        XCTAssertFalse(SpeechPreset.fast.values.smartCleanup)
        XCTAssertTrue(SpeechPreset.accurate.values.smartCleanup)
    }

    func testAHandChangeIsCustomAndNamed() {
        var values = SpeechPreset.accurate.values
        // Not Cleanup: turning AI cleanup off in Accurate is exactly Fast.
        values.vadEnabled = false

        XCTAssertNil(SpeechPreset.matching(values))
        XCTAssertEqual(values.differences(from: SpeechPreset.accurate.values), ["Skip silence"])
    }
}
