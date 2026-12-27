import XCTest
@testable import macPiano

final class KeyInputPolicyTests: XCTestCase {
    func testPollNeverStartsKeysWithoutAMouseHeldInTheApp() {
        // Spotlight, Raycast, input methods: macPiano stays active and key but gets no key events.
        XCTAssertFalse(KeyInputPolicy.pollMayStart(suspended: false, mouseHeldInApp: false, modifiersDown: false, realPress: true))
    }

    func testPollMayStartKeysWhileAControlHoldsTheMouse() {
        XCTAssertTrue(KeyInputPolicy.pollMayStart(suspended: false, mouseHeldInApp: true, modifiersDown: false, realPress: true))
    }

    // Round 72: key 42 (\) read as 'down' with nothing pressed (stale state) started G whenever a mouse button was held.
    func testPollNeverStartsAKeyWithoutARealPress() {
        XCTAssertFalse(KeyInputPolicy.pollMayStart(suspended: false, mouseHeldInApp: true, modifiersDown: false, realPress: false))
    }

    func testPollDoesNotStartKeysWhenSuspendedOrWithCommandControl() {
        XCTAssertFalse(KeyInputPolicy.pollMayStart(suspended: true, mouseHeldInApp: true, modifiersDown: false, realPress: true))
        XCTAssertFalse(KeyInputPolicy.pollMayStart(suspended: false, mouseHeldInApp: true, modifiersDown: true, realPress: true))
    }

    // MARK: Which polled 'down' readings are real presses (1.0.5)

    private func up(_ p: inout PolledPresses, _ code: UInt16 = 42, _ n: Int = PolledPresses.settleTicks) {
        for _ in 0..<n { XCTAssertFalse(p.read(code, down: false)) }
    }

    // Playing keys while a slider or another control holds the mouse, fast repeats included.
    func testRealPressesCountOnceEach() {
        var p = PolledPresses()
        up(&p)
        for _ in 0..<3 {
            XCTAssertTrue(p.read(42, down: true))
            XCTAssertFalse(p.read(42, down: true))                  // still held
            up(&p, 42, 1)
        }
    }

    // The bug: Liz clicks back into macPiano and the state of a key nobody touches goes up -> down during that click.
    func testTheClickThatActivatesMacPianoNeverCounts() {
        XCTAssertFalse(PolledPresses.mousePressCounts(ownedTicks: 0))
        XCTAssertFalse(PolledPresses.mousePressCounts(ownedTicks: PolledPresses.ownedTicks - 1))
        XCTAssertTrue(PolledPresses.mousePressCounts(ownedTicks: PolledPresses.ownedTicks))
    }

    func testStaleDownThatComesBackEarlyInAClickIsNotAPress() {
        for code in KeyMap.tracked + ExtraKeys.iso.codes {
            var p = PolledPresses()
            up(&p, code, PolledPresses.settleTicks - 1)
            for _ in 0..<50 { XCTAssertFalse(p.read(code, down: true)) }
        }
    }

    func testStaleDownKeyThatFlickersUpIsNotAPress() {
        var p = PolledPresses()
        for _ in 0..<50 { XCTAssertFalse(p.read(42, down: true)) }
        up(&p, 42, 1)
        XCTAssertFalse(p.read(42, down: true))
    }

    func testReadingsFromBeforeTheMousePressAreForgotten() {
        var p = PolledPresses()
        up(&p)
        p.reset()
        XCTAssertFalse(p.read(42, down: true))
    }

    // MARK: The computer-keyboard piano works in every mode (Round 49 reverted Round 48)

    func testEveryMappedKeyIsActive() {
        for code in KeyMap.tracked {
            XCTAssertTrue(KeyInputPolicy.isActiveKey(code, sustainKey: 0), "key \(code)")
        }
        XCTAssertFalse(KeyInputPolicy.isActiveKey(50, sustainKey: 0))   // unmapped key
    }

    func testSustainKeySettingPicksSpaceAndTab() {
        XCTAssertTrue(KeyInputPolicy.isActiveKey(KeyMap.sustain, sustainKey: 1))
        XCTAssertFalse(KeyInputPolicy.isActiveKey(KeyMap.sustainAlt, sustainKey: 1))
        XCTAssertFalse(KeyInputPolicy.isActiveKey(KeyMap.sustain, sustainKey: 2))
        XCTAssertTrue(KeyInputPolicy.isActiveKey(KeyMap.sustainAlt, sustainKey: 2))
    }
}
