import Foundation
import Testing
@testable import Shush

@Suite("Dictation bar text")
@MainActor
struct HUDTextTests {
    @Test("Short text is left alone")
    func short() {
        #expect(HUDPill.fitted("hello there", width: 230) == "hello there")
    }

    private let words = (1...80).map { "word\($0)" }

    @Test("Long English text loses whole words and is marked after the last one")
    func english() {
        let shown = HUDPill.fitted(words.joined(separator: " "), width: 230)
        #expect(shown.hasSuffix("word80…"))
        check(shown.dropLast(), against: words)
    }

    @Test("Long Arabic text loses whole words and is marked after the last one")
    func arabic() {
        let words = (1...80).map { "كلمة\($0)" } + ["Google", "Meet؟"]
        let shown = HUDPill.fitted(words.joined(separator: " "), width: 230)
        #expect(shown.hasSuffix("Meet؟…"))
        check(shown.dropLast(), against: words)
    }

    @Test("Dots the Arabic engine already added are not doubled")
    func dots() {
        let shown = HUDPill.fitted(words.joined(separator: " ") + "...", width: 230)
        #expect(shown.hasSuffix("word80..."))
    }

    @Test("The bar's own messages follow the language", arguments: [false, true])
    func messages(isArabic: Bool) {
        func label(_ state: DictationController.State) -> String {
            HUDPill(state: state, transcript: "", level: { 0 }, isArabic: isArabic, download: nil).label
        }
        #expect(label(.listening) == (isArabic ? "أستمع إليك…" : "Listening…"))
        #expect(label(.finishing) == (isArabic ? "جارٍ الكتابة…" : "Transcribing…"))
    }

    @Test("Direction follows the words, not only the first one", arguments: [
        ("Jira مش شغال", true), ("افتح pull request review", true), ("The word شوش means hush", false),
        ("Google Meet", false), ("12", false),
    ])
    func direction(text: String, expected: Bool) {
        #expect(text.isRightToLeft == expected)
    }

    private func check(_ shown: Substring, against words: [String]) {
        let kept = shown.split(separator: " ").map(String.init)
        #expect(!kept.isEmpty && kept.count < words.count)
        #expect(kept == Array(words.suffix(kept.count)))
    }
}
