import XCTest
@testable import Shush
@testable import ShushDictionary

@MainActor
final class DictionaryFitTests: XCTestCase {
    func testWhenItFitsSurvivesTheFile() {
        let entries = [
            DictionaryEntry(kind: .correction, write: "BAUS", hear: "boss", note: "a service", onlyWhenFits: true),
            DictionaryEntry(kind: .correction, write: "page", hear: "beige", isEnabled: false, onlyWhenFits: true),
        ]
        let parsed = DictionaryStore.parse(entries.map(\.fileLine).joined(separator: "\n") + "\n")
        XCTAssertEqual(parsed.map(\.hear), ["boss", "beige"])
        XCTAssertEqual(parsed.map(\.onlyWhenFits), [true, true])
        XCTAssertEqual(parsed.map(\.isEnabled), [true, false])
        XCTAssertEqual(parsed[0].note, "a service")
    }

    func testOnlyABareBReplaces() {
        XCTAssertTrue(FitChecker.isYes(" B.\n"))
        XCTAssertFalse(FitChecker.isYes("A"))
        XCTAssertFalse(FitChecker.isYes("Both are fine"))
        XCTAssertFalse(FitChecker.isYes(""))
    }
}
