import XCTest
@testable import Shush

final class SilenceGateTests: XCTestCase {
    func testKeepsEverythingBeforeTheFirstVoice() {
        var gate = SilenceGate(threshold: 0.15, tail: 1.5)

        // A quiet start of a word, or a slow start, long past the tail.
        for time in [100.0, 101.0, 105.0] {
            XCTAssertTrue(gate.keeps(level: 0.05, at: time))
        }
    }

    func testKnowsWhenNothingWasSaid() {
        var gate = SilenceGate(threshold: 0.15, tail: 1.5)

        _ = gate.keeps(level: 0.05, at: 1)
        XCTAssertFalse(gate.heardVoice)
        _ = gate.keeps(level: 0.2, at: 2)
        _ = gate.keeps(level: 0.0, at: 9)
        XCTAssertTrue(gate.heardVoice)
    }

    func testSkipsLongSilenceAfterVoiceAndResumes() {
        var gate = SilenceGate(threshold: 0.15, tail: 1.5)

        XCTAssertTrue(gate.keeps(level: 0.6, at: 10))
        XCTAssertTrue(gate.keeps(level: 0.0, at: 11.5))
        XCTAssertFalse(gate.keeps(level: 0.0, at: 11.6))
        XCTAssertTrue(gate.keeps(level: 0.15, at: 20))
        XCTAssertTrue(gate.keeps(level: 0.0, at: 21))
    }
}
