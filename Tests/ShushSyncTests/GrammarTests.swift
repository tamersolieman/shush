import XCTest
@testable import Shush

final class GrammarTests: XCTestCase {
    func testPositionsCountUTF16AcrossLines() {
        XCTAssertEqual(GrammarFlag.utf16Offset(line: 1, character: 2, in: "a 😀\nbcd"), 7)
    }

    func testApplyingAFix() {
        let fix = GrammarFlag.Fix(range: NSRange(location: 8, length: 2), text: "a")
        XCTAssertEqual(GrammarFlag.applying(fix, to: "This is an test."), "This is a test.")
    }

    /// Runs the real checker: `HARPER_LS=/path/to/harper-ls swift test --filter Grammar`.
    func testHarperFlagsAndAcceptsDictionaryWords() throws {
        let path = ProcessInfo.processInfo.environment["HARPER_LS"]
        try XCTSkipUnless(path != nil, "harper-ls not given")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("shush-harper-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let harper = HarperClient(executable: URL(fileURLWithPath: path!), home: home)
        defer { harper.stop() }

        let flags = try harper.check("This is an test.")
        let fix = try XCTUnwrap(flags.first?.fixes.first)
        XCTAssertEqual(GrammarFlag.applying(fix, to: "This is an test."), "This is a test.")
        XCTAssertFalse(try harper.check("We use Nimvoo daily.").isEmpty)
        XCTAssertTrue(try harper.check("We use Nimvoo daily.", accepting: ["Nimvoo"]).isEmpty)
    }
}
