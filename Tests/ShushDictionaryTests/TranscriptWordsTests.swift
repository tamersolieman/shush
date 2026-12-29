import Testing

@testable import ShushDictionary

struct TranscriptWordsTests {
    private let transcript = TranscriptWords("Please ask cloth code, to check the rubo.")

    @Test func splitsWordsWithoutPunctuation() {
        #expect(transcript.words == ["Please", "ask", "cloth", "code", "to", "check", "the", "rubo"])
    }

    @Test func replacesSeveralWordsAndKeepsPunctuation() {
        #expect(transcript.phrase(2...3) == "cloth code")
        #expect(transcript.replacing(2...3, with: "Claude Code") == "Please ask Claude Code, to check the rubo.")
        #expect(transcript.replacing(7...7, with: "repo") == "Please ask cloth code, to check the repo.")
    }

    @Test func clickingExtendsAndResetsTheSelection() {
        #expect(TranscriptWords.selection(nil, clicking: 2) == 2...2)
        #expect(TranscriptWords.selection(2...2, clicking: 4) == 2...4)
        #expect(TranscriptWords.selection(2...4, clicking: 1) == 1...4)
        #expect(TranscriptWords.selection(1...4, clicking: 3) == 3...3)
        #expect(TranscriptWords.selection(3...3, clicking: 3) == nil)
    }
}
