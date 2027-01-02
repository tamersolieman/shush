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

    func testDownloadNameCarriesTheVersion() {
        XCTAssertEqual(UpdateChecker.downloadURL(for: "0.15.2").lastPathComponent, "Shush-0.15.2.dmg")
        for bad in [nil, "", "+1.0", "../x", "1..2"] as [String?] {
            XCTAssertEqual(UpdateChecker.downloadURL(for: bad).lastPathComponent, "Shush.dmg")
        }
    }
}
