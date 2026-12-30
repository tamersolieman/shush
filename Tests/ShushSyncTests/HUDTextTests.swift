import Foundation
import Testing
@testable import Shush

@Suite("Dictation bar text")
@MainActor
struct HUDTextTests {
    @Test("Short text is left alone", arguments: [false, true])
    func short(rightToLeft: Bool) {
        #expect(HUDPill.fitted("hello there", width: 230, rightToLeft: rightToLeft) == "hello there")
    }

    private let words = (1...80).map { "word\($0)" }

    @Test("Long English text loses whole words and is marked at the start")
    func english() {
        let shown = HUDPill.fitted(words.joined(separator: " "), width: 230, rightToLeft: false)
        #expect(shown.hasPrefix("… "))
        check(shown.dropFirst(2), against: words)
    }

    @Test("Long Arabic text loses whole words and is marked after the last one")
    func arabic() {
        let words = (1...80).map { "كلمة\($0)" } + ["Google", "Meet؟"]
        let shown = HUDPill.fitted(words.joined(separator: " "), width: 230, rightToLeft: true)
        #expect(shown.hasSuffix("Meet؟…"))
        check(shown.dropLast(), against: words)
    }

    @Test("Dots the Arabic engine already added are not doubled")
    func dots() {
        let shown = HUDPill.fitted(words.joined(separator: " ") + "...", width: 230, rightToLeft: true)
        #expect(shown.hasSuffix("word80..."))
    }

    @Test("The bar's own messages follow the language", arguments: [false, true])
    func messages(isArabic: Bool) {
        func label(_ state: DictationController.State) -> String {
            HUDPill(state: state, transcript: "", level: 0, isArabic: isArabic, download: nil).label
        }
        #expect(label(.listening) == (isArabic ? "أستمع إليك…" : "Listening…"))
        #expect(label(.finishing) == (isArabic ? "جارٍ الكتابة…" : "Transcribing…"))
    }

    private func check(_ shown: Substring, against words: [String]) {
        let kept = shown.split(separator: " ").map(String.init)
        #expect(!kept.isEmpty && kept.count < words.count)
        #expect(kept == Array(words.suffix(kept.count)))
    }
}
