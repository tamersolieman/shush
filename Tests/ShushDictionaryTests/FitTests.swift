import XCTest
@testable import ShushDictionary

final class FitTests: XCTestCase {
    private func corrector(_ entries: [DictionaryEntry]) -> DictionaryCorrector { DictionaryCorrector(entries: entries) }
    private let page = DictionaryEntry(kind: .correction, write: "page", hear: "beige", onlyWhenFits: true)

    func testApplyNeverUsesAWhenItFitsRule() {
        XCTAssertEqual(corrector([page]).apply(to: "open the beige").text, "open the beige")
    }

    func testCandidatesCarryBothSentences() {
        let found = corrector([page]).fitCandidates(in: "Hi. Open the Beige now. The beige wall")
        XCTAssertEqual(found.map(\.heard), ["Beige", "beige"])
        XCTAssertEqual(found[0].sentence, "Open the Beige now.")
        XCTAssertEqual(found[0].replaced, "Open the page now.")
        XCTAssertEqual(found[1].sentence, "The beige wall")
    }

    func testReplaceOnlyAcceptedThenTakeItBack() {
        let text = "the page says the beige is beige"
        let found = corrector([page]).fitCandidates(in: text)
        let result = DictionaryCorrector.replacing([found[0]], in: text)
        XCTAssertEqual(result.text, "the page says the page is beige")
        XCTAssertEqual(DictionaryCorrector.reverting(result.changes, in: "The page says the page is beige."),
                       "The page says the beige is beige.")
    }

    func testNothingIsTakenBackWhenTheWordCountChanged() {
        let text = "the page says the beige"
        let result = DictionaryCorrector.replacing(corrector([page]).fitCandidates(in: text), in: text)
        XCTAssertNil(DictionaryCorrector.reverting(result.changes, in: "page, page, page"))
    }

    func testModeIsKeptPerMishearing() {
        let word = DictionaryWord(write: "BAUS", mishearings: ["boss", "paws"], whenItFits: ["Boss"])
        XCTAssertEqual(word.entries.map(\.onlyWhenFits), [true, false])
        XCTAssertEqual(word.entries[0].fileLine, "# fits: boss -> BAUS")
        XCTAssertEqual(DictionaryWord.group(word.entries).first?.whenItFits, ["boss"])
    }

    func testSavingAWordAgainTakesTheNewMode() {
        let old = DictionaryWord(write: "page", mishearings: ["beige"], whenItFits: ["beige"]).entries
        let saved = DictionaryWord.saving(DictionaryWord(write: "page", mishearings: ["beige"]), replacing: nil, in: old)
        XCTAssertEqual(saved.map(\.onlyWhenFits), [false])
    }

    func testAnEverydayWordIsNotWarnedAboutWhenItFits() {
        XCTAssertTrue(DictionaryWarning.check(
            DictionaryEntry(kind: .correction, write: "BAUS", hear: "page", onlyWhenFits: true)).isEmpty)
    }
}
