import XCTest
@testable import ShushDictionary

final class WordDiffTests: XCTestCase {
    func testOnlyChangedWordsAreMarked() {
        let words = WordDiff.marking("He goes home\nnow.", against: "He go home\nnow.")
        XCTAssertEqual(words.filter(\.isNew).map(\.text), ["goes "])
        XCTAssertEqual(words.map(\.text).joined(), "He goes home\nnow.")
    }

    func testUnchangedTextHasNoMarks() {
        XCTAssertFalse(WordDiff.marking("Same words here", against: "Same words here").contains(where: \.isNew))
    }
}
