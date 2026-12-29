import ShushDictionary
import Testing

@testable import Shush

@MainActor
@Suite("Dictionary notes in the file")
struct DictionaryNoteTests {
    @Test("a note survives writing and reading back, including on a disabled entry")
    func roundTrip() {
        var entry = DictionaryEntry.correction(hear: "gyra", write: "Jira")
        entry.note = "Issue tracker"
        entry.isEnabled = false
        let parsed = DictionaryStore.parse(entry.fileLine + "\nrepo\n")
        #expect(parsed.map(\.note) == ["Issue tracker", ""])
        #expect(parsed.map(\.isEnabled) == [false, true])
    }
}
