import Testing

@testable import ShushDictionary

struct DictionaryWordTests {
    private let entries: [DictionaryEntry] = [
        .correction(hear: "cloth code", write: "Claude"),
        .correction(hear: "rubo", write: "repo"),
        .correction(hear: "cloud", write: "Claude"),
    ]

    @Test func groupsMishearingsUnderOneWord() {
        let words = DictionaryWord.group(entries)
        #expect(words.map(\.write) == ["Claude", "repo"])
        #expect(words[0].mishearings == ["cloth code", "cloud"])
    }

    @Test func addingAnExistingWordKeepsItsMishearings() {
        let saved = DictionaryWord.saving(
            DictionaryWord(write: "repo", mishearings: ["ripo"]), replacing: nil, in: entries)
        #expect(DictionaryWord.group(saved).first { $0.write == "repo" }?.mishearings == ["ripo", "rubo"])
    }

    @Test func editingReplacesTheWordsLines() {
        let saved = DictionaryWord.saving(
            DictionaryWord(write: "Claude", mishearings: ["clod"]), replacing: "Claude", in: entries)
        #expect(saved.map(\.hear) == ["clod", "rubo"])
    }

    @Test func aWordWithNoMishearingIsATerm() {
        #expect(DictionaryWord(write: "Jira", mishearings: [" "]).entries.map(\.kind) == [.term])
    }

    @Test func noteIsWrittenAsACommentAboveTheEntry() {
        var entry = DictionaryEntry.correction(hear: "gyra", write: "Jira")
        entry.note = "Issue tracker"
        #expect(entry.fileLine == "# note: Issue tracker\ngyra -> Jira")
    }

    @Test func mergeKeepsANoteOnlyTheOtherSideHas() {
        var remote = DictionaryEntry.correction(hear: "gyra", write: "Jira")
        remote.note = "Issue tracker"
        let merged = DictionaryEntry.union(local: [.correction(hear: "gyra", write: "Jira")], remote: [remote])
        #expect(merged.map(\.note) == ["Issue tracker"])
    }

    @Test(arguments: [
        ("ask cloth code", "ask Claude"),
        ("open the rubo", "open the repo"),
        ("send the bdf", "send the PDF"),
        ("check gyra", "check Jira"),
        ("go to the beige", "go to the page"),
    ])
    func correctsTheReportedMisses(input: String, expected: String) {
        let corrector = DictionaryCorrector(entries: [
            .correction(hear: "cloth code", write: "Claude"),
            .correction(hear: "rubo", write: "repo"),
            .correction(hear: "bdf", write: "PDF"),
            .correction(hear: "gyra", write: "Jira"),
            .correction(hear: "beige", write: "page"),
        ])
        #expect(corrector.apply(to: input).text == expected)
    }

    @Test func secondPassDoesNotExpandAWordTwice() {
        let corrector = DictionaryCorrector(entries: [.correction(hear: "Claude", write: "Claude Code")])
        let first = corrector.apply(to: "ask Claude")
        let second = corrector.apply(to: first.text, skipping: Set(first.applied.map(\.to)))
        #expect(second.text == "ask Claude Code")
    }
}
