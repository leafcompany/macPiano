import XCTest
import CryptoKit
@testable import macPiano

final class AboutWindowTests: XCTestCase {
    // The files in Views/AboutWindow are copies. Their first line holds a checksum of the rest, so an edit made here is noticed.
    func testCopiedFilesAreUnchanged() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("macPiano/Views/AboutWindow")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let parts = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let sum = SHA256.hash(data: Data((parts.last ?? "").utf8)).map { String(format: "%02x", $0) }.joined()
            XCTAssertTrue(parts.first?.hasSuffix("checksum " + sum) == true,
                          file.lastPathComponent + " was edited here. Edit it in AboutWindow and copy it again.")
        }
    }

    func testPicturesExist() {
        for picture in AboutView.content.banners.map(\.picture) + AboutView.content.badges.map(\.picture) {
            XCTAssertNotNil(picture.light)
            XCTAssertNotNil(picture.dark)
        }
    }
}
