import Foundation
import Testing
@testable import SpikeCore

@Test func arabicIsDetected() {
    #expect(TextRules.isMostlyArabic("هذا نص عربي"))
    #expect(TextRules.isMostlyArabic("اجتماع الفريق Scrum غدا"))
    #expect(!TextRules.isMostlyArabic("This is English with one word مرن"))
    #expect(!TextRules.isMostlyArabic("123 !?"))
}

@Test func paragraphsAndLines() {
    #expect(TextRules.paragraphs("one\nstill one\n\ntwo\n\n\n") == ["one\nstill one", "two"])
    #expect(TextRules.lines(" a \n\nb\n") == ["a", "b"])
    #expect(TextRules.wordCount("one two\nthree") == 3)
}

@Test func offsetsCountInUTF16() {
    let text = "😀 an\nteh"
    #expect(TextRules.utf16Offset(line: 0, character: 3, in: text) == 3)
    #expect(TextRules.utf16Offset(line: 1, character: 0, in: text) == 6)
    #expect(TextRules.utf16Offset(line: 9, character: 9, in: text) == 9)
}

/// Runs against the real program. CI sets HARPER_LS to the downloaded binary.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HARPER_LS"] != nil))
func harperFindsErrorsRecoversAndStoresNoText() throws {
    let binary = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HARPER_LS"]!)
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("spike-\(UUID())")
    defer { try? FileManager.default.removeItem(at: home) }
    let client = HarperClient(executable: binary, home: home)
    defer { client.stop() }

    let text = "😀 This is an test.\nShe go to teh zebrafish store."
    let lints = try client.check(text)
    let article = try #require(lints.first { $0.text == "an" })
    #expect(article.range.location == 11)
    #expect(article.suggestions.contains("a"))
    #expect(try client.check("All good here.").isEmpty)
    #expect(try client.recheckTime(text) < 5)

    client.killForTest()
    #expect(try !client.check(text).isEmpty)
    client.stop()

    let files = FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL } ?? []
    for file in files {
        let contents = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        #expect(!contents.contains("zebrafish"))
    }
}
