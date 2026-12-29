import XCTest
@testable import Shush

final class GrammarAutoFixTests: XCTestCase {
    private func flag(_ word: String, in text: String, fixes: [String]) -> GrammarFlag {
        let range = (text as NSString).range(of: word)
        return GrammarFlag(
            text: word, range: range, message: "",
            fixes: fixes.map { GrammarFlag.Fix(range: range, text: $0) })
    }

    func testAppliesEveryClearFix() {
        let text = "this are an test"
        let flags = [
            flag("are", in: text, fixes: ["is"]),
            flag("an", in: text, fixes: ["a"]),
        ]

        let (fixed, count) = GrammarAutoFix.applying(flags, to: text, protected: [])

        XCTAssertEqual(fixed, "this is a test")
        XCTAssertEqual(count, 2)
    }

    func testLeavesDoubtfulWordsNamesAndDictionaryWords() {
        let text = "ask Mozn about teh kanbn"
        let flags = [
            flag("Mozn", in: text, fixes: ["Moon"]),
            flag("teh", in: text, fixes: ["the", "ten"]),
            flag("kanbn", in: text, fixes: ["kanban"]),
        ]

        let (fixed, count) = GrammarAutoFix.applying(flags, to: text, protected: ["kanbn"])

        XCTAssertEqual(fixed, text)
        XCTAssertEqual(count, 0)
    }
}
