import XCTest
@testable import Shush
@testable import ShushDictionary

/// Asks the real on-device model. Skipped unless asked for: `SHUSH_MODEL_EVAL=1 swift test --filter FitModelEval`.
/// Pass mark: no replacement in any of the ordinary sentences.
final class FitModelEvalTests: XCTestCase {
    private let rules = [
        DictionaryEntry(kind: .correction, write: "page", hear: "beige", onlyWhenFits: true),
        DictionaryEntry(
            kind: .correction, write: "BAUS", hear: "boss", note: "the analytics service we deploy", onlyWhenFits: true),
        DictionaryEntry(
            kind: .correction, write: "FOCAL", hear: "vocal", note: "our fraud detection product", onlyWhenFits: true),
    ]

    private let ordinary = [
        "The wall is painted beige.", "I like the beige jacket more than the blue one.",
        "We chose a beige sofa for the living room.", "Her car is beige.", "Can you order the beige curtains?",
        "My boss asked for the report.", "I will talk to my boss tomorrow.", "She is the boss of the sales team.",
        "His new boss seems very kind.", "Ask your boss if you can leave early.", "The boss approved the budget.",
        "He was very vocal in the meeting.", "She takes vocal lessons on Monday.",
        "Customers have been vocal about the price.", "The vocal track is too loud.", "I need to rest my vocal cords.",
        "so i told my boss we need more time", "The boss was in the office when the server room flooded.",
        "Our boss wants the fraud report by Sunday.", "He is a vocal critic of the new fraud policy.", "the beige one looks better on you",
        "we should be more vocal about quality", "my boss is on leave this week",
    ]

    private let meant = [
        "Open the settings beige and scroll down.", "The landing beige loads very slowly.",
        "Add a new beige in Notion for the meeting.", "Please refresh the beige.",
        "We deployed boss to production last night.", "The boss dashboard shows yesterday's traffic.",
        "Restart the boss service after the release.", "The vocal team fixed the fraud alert.",
        "Vocal flagged this transaction as suspicious.", "We ship the new vocal release next sprint.",
    ]

    func testModelChoices() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SHUSH_MODEL_EVAL"] == "1", "model check not requested")
        let corrector = DictionaryCorrector(entries: rules)
        var wrong = 0
        var right = 0
        for (sentences, shouldReplace) in [(ordinary, false), (meant, true)] {
            for sentence in sentences {
                let candidate = try XCTUnwrap(corrector.fitCandidates(in: sentence).first)
                let started = ContinuousClock.now
                let replaced = await FitChecker.belongs(candidate)
                print("FIT \(shouldReplace ? "meant" : "ordinary") replaced=\(replaced) \(ContinuousClock.now - started) | \(sentence)")
                if replaced && !shouldReplace { wrong += 1 }
                if replaced && shouldReplace { right += 1 }
            }
        }
        print("FIT total: \(wrong) wrong of \(ordinary.count), \(right) caught of \(meant.count)")
        XCTAssertEqual(wrong, 0)
    }
}
