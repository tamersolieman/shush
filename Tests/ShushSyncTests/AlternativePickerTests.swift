import XCTest
@testable import Shush

final class AlternativePickerTests: XCTestCase {
    private func pick(_ alternatives: [String], corrected: (String) -> String = { $0 }) -> String {
        AlternativePicker.pick(alternatives, terms: ["Jira", "Claude Code", "PNG"], corrected: corrected)
    }

    func testTakesTheGuessWithMoreDictionaryWords() {
        XCTAssertEqual(pick(["the gyra ticket", "the Jira ticket"]), "the Jira ticket")
        XCTAssertEqual(pick(["a Jira BNG", "a gyra PNG", "a Jira PNG"]), "a Jira PNG")
    }

    func testKeepsTheFirstChoiceWithoutAGain() {
        XCTAssertEqual(pick(["open the page", "open a page"]), "open the page")
        XCTAssertEqual(pick(["Jira is up", "jira is app"]), "Jira is up")
    }

    func testMatchesWholeWordsOnly() {
        XCTAssertEqual(pick(["the pings", "the PNGs"]), "the pings")
        XCTAssertEqual(pick(["open cloud code", "open claude code"]), "open claude code")
    }

    func testCountsWhatTheDictionaryWillCorrect() {
        let corrected: (String) -> String = { $0.replacingOccurrences(of: "gyra", with: "Jira") }
        XCTAssertEqual(pick(["the gear a ticket", "the gyra ticket"], corrected: corrected), "the gyra ticket")
    }

    func testNoGuesses() {
        XCTAssertEqual(pick([]), "")
    }
}
