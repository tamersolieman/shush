import XCTest
@testable import Shush

final class SpeechPresetTests: XCTestCase {
    func testEachPresetMatchesItself() {
        for preset in SpeechPreset.allCases {
            XCTAssertEqual(SpeechPreset.matching(preset.values), preset)
        }
    }

    func testOnlyAccurateListensForTheDictionaryAndChecksContext() {
        XCTAssertEqual(SpeechPreset.fast.values.engine, .apple)
        XCTAssertEqual(SpeechPreset.accurate.values.engine, .appleDictionary)
        XCTAssertFalse(SpeechPreset.fast.values.checkWhenItFits)
        XCTAssertTrue(SpeechPreset.accurate.values.checkWhenItFits)
        XCTAssertFalse(SpeechPreset.allCases.contains { $0.values.smartCleanup })
    }

    func testAHandChangeIsCustomAndNamed() {
        var values = SpeechPreset.accurate.values
        values.smartCleanup = true

        XCTAssertNil(SpeechPreset.matching(values))
        XCTAssertEqual(values.differences(from: SpeechPreset.accurate.values), ["Cleanup"])
    }
}
