import XCTest
@testable import Shush

final class RewriterTests: XCTestCase {
    func testInstructionsCarryTheDictionaryAndForbidAnswering() {
        let text = Rewriter.instructions(for: .formal, keeping: ["FOCAL"])
        XCTAssertTrue(text.contains("FOCAL"))
        XCTAssertTrue(text.contains("Never answer"))
    }

    func testARefusalIsNotOfferedAsTheEdit() {
        XCTAssertTrue(Rewriter.isRefusal("I\u{2019}m sorry, but I can't help with that.", of: "he go home"))
        XCTAssertFalse(Rewriter.isRefusal("I'm sorry, I can't make it today.", of: "im sorry i cant make it today"))
        XCTAssertFalse(Rewriter.isRefusal("He went home.", of: "he go home"))
    }

    /// Real model on made-up text: `SHUSH_MODEL_EVAL=1 swift test --filter Rewriter`.
    func testModelRewritesWithoutAnswering() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SHUSH_MODEL_EVAL"] == "1", "model check not requested")
        let samples = [
            "He go to the office yesterday and forget his badge.",
            "can you send me the report before thursday",
            "What time does the release start?",
        ]
        for tone in Tone.allCases {
            for sample in samples {
                let start = ContinuousClock.now
                let result = try await Rewriter.rewrite(sample, tone: tone, keeping: [])
                print("REWRITE [\(tone.rawValue)] \(ContinuousClock.now - start) | \(sample) => \(result)")
            }
        }
    }
}
