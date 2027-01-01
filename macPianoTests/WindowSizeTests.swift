import XCTest
@testable import macPiano

final class WindowSizeTests: XCTestCase {
    func testWidthsFollowTheScreen() {
        // usable width, minimum, default
        for (usable, smallest, new) in [(1680, 1430, 1580), (1512, 1430, 1512), (1440, 1430, 1440), (1352, 1352, 1352), (1280, 1280, 1280), (1024, 1210, 1210)] as [(CGFloat, CGFloat, CGFloat)] {
            XCTAssertEqual(WindowSize.minWidth(onScreen: usable), smallest)
            XCTAssertEqual(WindowSize.defaultWidth(onScreen: usable), new)
        }
        XCTAssertEqual(WindowSize.minWidth(onScreen: nil), WindowSize.minWidth)
        XCTAssertEqual(WindowSize.defaultWidth(onScreen: nil), WindowSize.defaultWidth)
    }

    func testWindowStaysOnItsScreen() {
        let small = NSRect(x: 0, y: 0, width: 1280, height: 775)
        XCTAssertEqual(WindowSize.fitted(NSRect(x: 100, y: 50, width: 1580, height: 389), in: small), NSRect(x: 0, y: 50, width: 1280, height: 389))
        let big = NSRect(x: 0, y: 0, width: 1680, height: 1020)
        XCTAssertEqual(WindowSize.fitted(NSRect(x: 470, y: 50, width: 1430, height: 389), in: big), NSRect(x: 250, y: 50, width: 1430, height: 389))
        let fine = NSRect(x: 204, y: 316, width: 1430, height: 389)
        XCTAssertEqual(WindowSize.fitted(fine, in: big), fine)
    }
}
