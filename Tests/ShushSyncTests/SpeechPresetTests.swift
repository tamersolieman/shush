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
        values.smartCleanup = false

        XCTAssertNil(SpeechPreset.matching(values))
        XCTAssertEqual(values.differences(from: SpeechPreset.accurate.values), ["Cleanup"])
    }
}
