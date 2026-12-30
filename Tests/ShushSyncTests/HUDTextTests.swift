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

    @Test("Long text loses whole words from the start", arguments: ["english", "عربي"])
    func long(word: String) {
        let words = (1...80).map { "\(word)\($0)" }
        let shown = HUDPill.fitted(words.joined(separator: " "), width: 230)
        #expect(shown.hasPrefix("… "))
        let kept = shown.dropFirst(2).split(separator: " ").map(String.init)
        #expect(!kept.isEmpty && kept.count < words.count)
        #expect(kept == Array(words.suffix(kept.count)))
    }
}
