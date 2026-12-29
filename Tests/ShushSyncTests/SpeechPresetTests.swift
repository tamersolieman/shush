import XCTest
@testable import Shush

final class SpeechPresetTests: XCTestCase {
    func testEachPresetMatchesItself() {
        for preset in SpeechPreset.allCases {
            XCTAssertEqual(SpeechPreset.matching(preset.values), preset)
        }
    }

    func testOnlyAccurateChecksContextAndGrammar() {
        XCTAssertFalse(SpeechPreset.fast.values.checkWhenItFits || SpeechPreset.fast.values.fixGrammar)
        XCTAssertTrue(SpeechPreset.accurate.values.checkWhenItFits && SpeechPreset.accurate.values.fixGrammar)
        XCTAssertFalse(SpeechPreset.allCases.contains { $0.values.smartCleanup })
    }

    func testAHandChangeIsCustomAndNamed() {
        var values = SpeechPreset.accurate.values
        values.smartCleanup = true

        XCTAssertNil(SpeechPreset.matching(values))
        XCTAssertEqual(values.differences(from: SpeechPreset.accurate.values), ["Cleanup"])
    }
}
