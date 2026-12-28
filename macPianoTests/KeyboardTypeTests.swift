import XCTest
import AppKit
@testable import macPiano

// Automatic keyboard detection, the saved answers and the steps of the Identify Your Keyboard window.
final class KeyboardTypeTests: XCTestCase {
    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "macPianoTests." + UUID().uuidString)! }
    // 1 = ANSI, 2 = ISO, 3 = JIS, anything else unknown
    private func make(_ d: UserDefaults, number: Int) -> KeyboardTypes {
        KeyboardTypes(defaults: d, number: number, detect: { KeyboardType(rawValue: $0) })
    }

    func testMacOSTypes() {
        XCTAssertEqual(KeyboardType.detect(40), .ansi)      // the three types the Keyboard Setup Assistant assigns
        XCTAssertEqual(KeyboardType.detect(41), .iso)
        XCTAssertEqual(KeyboardType.detect(42), .jis)
        XCTAssertEqual(KeyboardType.detect(92), .iso)       // Liz's MacBook
        XCTAssertNil(KeyboardType.detect(0))
        XCTAssertNil(KeyboardType.detect(1_000_000))
    }

    func testDetectedTypeGivesTheExtraKeys() {
        for (number, keys) in [(1, ExtraKeys.none), (2, .iso), (3, .jis)] {
            let k = make(freshDefaults(), number: number)
            XCTAssertEqual(k.extraKeys, keys)
            XCTAssertNil(k.pending)                          // known: no window
        }
    }

    func testFollowsTheKeyboardOfTheLastKeyPress() {
        let k = make(freshDefaults(), number: 2)
        k.keyPressed(on: 1)
        XCTAssertEqual(k.extraKeys, .none)
        k.keyPressed(on: 2)
        XCTAssertEqual(k.extraKeys, .iso)
        k.choice = KeyboardType.jis.rawValue                 // a fixed choice wins on every keyboard
        k.keyPressed(on: 1)
        XCTAssertEqual(k.extraKeys, .jis)
    }

    func testUnknownKeyboardAsksOnce() {
        let d = freshDefaults()
        let k = make(d, number: 77)
        XCTAssertEqual(k.pending, 77)
        XCTAssertEqual(k.extraKeys, .none)
        k.identify(.jis, number: 77)
        XCTAssertNil(k.pending)
        XCTAssertEqual(k.extraKeys, .jis)
        XCTAssertEqual(k.choice, KeyboardType.jis.rawValue)  // the picker shows it
        k.choice = 0                                         // back to Automatic: the answer is still known
        let again = make(d, number: 77)                      // relaunch
        XCTAssertNil(again.pending)
        XCTAssertEqual(again.extraKeys, .jis)
        again.keyPressed(on: 78)                             // another unknown one asks for itself
        XCTAssertEqual(again.pending, 78)
        again.choice = KeyboardType.ansi.rawValue            // a fixed choice: nothing to ask
        XCTAssertNil(again.pending)
    }

    func testNotNowMeansANSIAndIsRemembered() {
        let d = freshDefaults()
        make(d, number: 77).dismiss(number: 77)
        let k = make(d, number: 77)
        XCTAssertNil(k.pending)
        XCTAssertEqual(k.current, .ansi)
        k.identify(.iso, number: 77)
        k.dismiss(number: 77)                                // Not Now from Settings changes nothing
        XCTAssertEqual(k.current, .iso)
        let known = make(freshDefaults(), number: 2)
        known.dismiss(number: 2)
        XCTAssertEqual(known.current, .iso)
        XCTAssertEqual(known.choice, 0)
    }

    func testIdentifyingAKnownKeyboard() {
        let k = make(freshDefaults(), number: 2)
        k.identify(.jis, number: 2)
        XCTAssertEqual(k.choice, KeyboardType.jis.rawValue)
        k.identify(.iso, number: 2)                          // same as macOS says: still the user's choice
        XCTAssertEqual(k.choice, KeyboardType.iso.rawValue)
    }

    func testSwappedISOKey() {
        let d = freshDefaults()
        make(d, number: 77).identify(.iso, number: 77, isoKey: ExtraKeys.section)
        let k = make(d, number: 77)
        XCTAssertEqual(k.extraKeys, .isoSwapped)
        XCTAssertEqual(KeyMap.offset(for: 10, scale: nil, extra: k.extraKeys), -1)
        XCTAssertNil(KeyMap.offset(for: 50, scale: nil, extra: k.extraKeys))
        XCTAssertEqual(KeyMap.offset(for: 10, scale: Scale.find("major-ionian")!, extra: .isoSwapped), -1)
        XCTAssertEqual(KeyMap.scaleLabel(step: -1, extra: .isoSwapped), "`")
        k.identify(.iso, number: 77, isoKey: ExtraKeys.grave)
        XCTAssertEqual(k.extraKeys, .iso)
    }

    func testOldTogglesMigrate() {
        XCTAssertEqual(KeyboardTypes.migrated(iso: false, jis: false, detected: nil), 0)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: .iso), 0)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: .ansi), KeyboardType.iso.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: nil), KeyboardType.iso.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: false, jis: true, detected: .iso), KeyboardType.jis.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: true, detected: .iso), KeyboardType.jis.rawValue)
        let d = freshDefaults()
        d.set(true, forKey: "x.isoKeys")
        XCTAssertEqual(make(d, number: 1).extraKeys, .iso)
        d.set(false, forKey: "x.isoKeys")                    // only once
        XCTAssertEqual(make(d, number: 1).extraKeys, .iso)
    }

    func testRecognizedTypeIsOnTop() {
        var s = KeyboardIdentification()
        s.press(50, japanese: false)
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
        s.selection = .jis                                   // clicking a row does not move it
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
        s.back()
        s.press(6, japanese: false)
        XCTAssertEqual(s.order, [.ansi, .iso, .jis])
        s.back()
        s.press(6, japanese: true)
        XCTAssertEqual(s.order, [.jis, .ansi, .iso])
        s.chooseManually(current: .iso)
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
    }

    func testKeyPresses() {
        for code in [50, 10] as [UInt16] {
            var s = KeyboardIdentification()
            s.press(code, japanese: true)
            XCTAssertEqual(s.step, .confirm)
            XCTAssertEqual(s.selection, .iso)
            XCTAssertEqual(s.isoKey, code)
        }
        var s = KeyboardIdentification()
        s.press(0, japanese: false)                          // A: wrong key, keeps listening
        XCTAssertEqual(s.step, .retry)
        XCTAssertTrue(s.listens)
        s.press(6, japanese: false)
        XCTAssertEqual(s.step, .confirm)
        XCTAssertEqual(s.selection, .ansi)
        s.press(50, japanese: false)                         // only the first press counts
        XCTAssertEqual(s.selection, .ansi)
        s.back()
        XCTAssertEqual(s.step, .press)
        s.press(6, japanese: true)
        XCTAssertEqual(s.selection, .jis)
        s.chooseManually(current: .iso)
        XCTAssertEqual(s.step, .choose)
        XCTAssertEqual(s.selection, .iso)
        XCTAssertNil(s.isoKey)
    }
}
