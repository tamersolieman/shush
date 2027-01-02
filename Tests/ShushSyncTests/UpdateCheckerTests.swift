import XCTest
@testable import Shush

final class UpdateCheckerTests: XCTestCase {
    func testNewerIsComparedByNumberNotByText() {
        XCTAssertTrue(UpdateChecker.isNewer("0.11.10", than: "0.11.9"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0", than: "0.11.9"))
        XCTAssertFalse(UpdateChecker.isNewer("0.11.9", than: "0.11.9"))
        XCTAssertFalse(UpdateChecker.isNewer("0.11.9", than: "0.11.10"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0.0", than: "1.0"))
    }

    func testOnlyADottedNumberIsReadAsAVersion() {
        XCTAssertEqual(UpdateChecker.version(from: "0.11.10\n"), "0.11.10")
        XCTAssertNil(UpdateChecker.version(from: ""))
        XCTAssertNil(UpdateChecker.version(from: "404: Not Found"))
        XCTAssertNil(UpdateChecker.version(from: "0.11."))
        XCTAssertNil(UpdateChecker.version(from: "v0.12"))
    }

    func testReadsTheMacVersionFromTheWebsite() {
        func read(_ json: String) -> String? { UpdateChecker.publishedVersion(in: Data(json.utf8)) }

        XCTAssertEqual(read(#"{"app":"shush","platforms":{"mac":{"version":"1.0.1"},"windows":{"version":"9.9.9"}}}"#), "1.0.1")
        XCTAssertNil(read(#"{"app":"shush","platforms":{"windows":{"version":"1.0.1"}}}"#))
        XCTAssertNil(read(#"{"app":"shush","platforms":{"mac":{"version":"next"}}}"#))
        XCTAssertNil(read("<!doctype html>"))
    }
}
