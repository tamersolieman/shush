import XCTest
@testable import ShushDictionary

final class ArabicCorrectionTests: XCTestCase {
    private let corrector = DictionaryCorrector(entries: [
        .correction(hear: "جيرا", write: "Jira"),
        .correction(hear: "سبرنت", write: "sprint"),
        .correction(hear: "بول ريكويست", write: "pull request"),
        .correction(hear: "بير", write: "Jira"),
        .correction(hear: "أجايل", write: "Agile"),
    ])

    private func fixed(_ text: String) -> String { corrector.apply(to: text).text }

    func testAttachedArticleIsKept() {
        XCTAssertEqual(fixed("افتح الجيرا"), "افتح الـJira")
        XCTAssertEqual(fixed("قبل السبرنت."), "قبل الـsprint.")
        XCTAssertEqual(fixed("راجع البول ريكويست"), "راجع الـpull request")
        XCTAssertEqual(fixed("والسبرنت وبالسبرنت للسبرنت"), "والـsprint وبالـsprint للـsprint")
    }

    func testSingleAttachedLetters() {
        XCTAssertEqual(fixed("وجيرا بجيرا"), "و Jira بـJira")
    }

    func testAlefFormsMatch() {
        XCTAssertEqual(fixed("فريق الاجايل"), "فريق الـAgile")
        XCTAssertEqual(fixed("إجايل"), "Agile")
    }

    func testOrdinaryWordsAreLeftAlone() {
        XCTAssertEqual(fixed("ده كبير"), "ده كبير")
        XCTAssertEqual(fixed("جيران"), "جيران")
    }

    func testArabicReplacementDoesNotDoubleTheArticle() {
        let corrector = DictionaryCorrector(entries: [.correction(hear: "اجتماع", write: "الاجتماع")])
        XCTAssertEqual(corrector.apply(to: "الاجتماع بالاجتماع").text, "الاجتماع بالاجتماع")
    }

    func testTriggerHeardWithTheArticle() {
        func fixed(_ hear: String, _ write: String, _ text: String) -> String {
            DictionaryCorrector(entries: [.correction(hear: hear, write: write)]).apply(to: text).text
        }
        XCTAssertEqual(fixed("الجيرا", "Jira", "الجيرا جيرا بالجيرا للجيرا"), "الـJira Jira بالـJira للـJira")
        XCTAssertEqual(fixed("الباك", "back", "الباك باك"), "الـback باك")
        XCTAssertEqual(fixed("اليكسا", "Alexa", "افتح اليكسا"), "افتح Alexa")
        XCTAssertEqual(fixed("الكس", "Alex", "كلم الكس"), "كلم Alex")
    }

    func testBackslashesAreKept() {
        for hear in ["باك", "back"] {
            let result = DictionaryCorrector(entries: [.correction(hear: hear, write: "C:\\Users")]).apply(to: hear)
            XCTAssertEqual(result.text, "C:\\Users")
            XCTAssertEqual(result.applied.first?.to, "C:\\Users")
        }
    }

    func testReportsWhatWasHeard() {
        XCTAssertEqual(
            corrector.apply(to: "افتح الجيرا").applied,
            [AppliedCorrection(from: "الجيرا", to: "Jira", count: 1)])
    }
}
