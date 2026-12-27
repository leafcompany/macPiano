import XCTest
@testable import macPiano

// 1.0.2: experimental 'Extra keys for ISO keyboards': ` = B below, ] = F# above the ' key's F, \ = G above that.
final class ISOKeysTests: XCTestCase {
    func testFlagDefaultsOff() {
        let d = UserDefaults(suiteName: "macPianoTests." + UUID().uuidString)!
        XCTAssertFalse(ExperimentalFlags(defaults: d).isOn(.isoKeys))
        XCTAssertEqual(ExperimentalFlag.isoKeys.title, "Extra keys for ISO keyboards")
    }

    func testChromaticMapping() {
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoGrave, scale: nil), nil)                       // off: unmapped
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoGrave, scale: nil, isoKeys: true), -1)         // B below the C
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoRightBracket, scale: nil, isoKeys: true), 18)  // F# above the ' key's F (17)
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoBackslash, scale: nil, isoKeys: true), 19)     // G
        XCTAssertEqual(KeyMap.offset(for: 39, scale: nil, isoKeys: true), 17)                      // ' unchanged
        XCTAssertFalse(KeyMap.isNoteKey(KeyMap.isoBackslash))
        XCTAssertTrue(KeyMap.isNoteKey(KeyMap.isoBackslash, isoKeys: true))
        XCTAssertEqual(Set(KeyMap.isoNotes.keys).intersection(KeyMap.tracked), [])                 // no clash with an existing key
    }

    func testPolicy() {
        for code in KeyMap.isoTracked {
            XCTAssertFalse(KeyInputPolicy.isActiveKey(code, sustainKey: 0))
            XCTAssertTrue(KeyInputPolicy.isActiveKey(code, sustainKey: 0, isoKeys: true))
        }
    }

    func testScaleMapping() {
        let major = Scale.find("major-ionian")!                   // C D E F G A B
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoGrave, scale: major, isoKeys: true), -1)          // B below
        XCTAssertEqual(KeyMap.offset(for: 39, scale: major, isoKeys: true), 17)                        // ' = step 10 = F next octave
        XCTAssertNil(KeyMap.offset(for: KeyMap.isoRightBracket, scale: major, isoKeys: true))         // ] is silent in scale mode (white keys only)
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoBackslash, scale: major, isoKeys: true), 19)       // step 11 = G, the degree right after '
        XCTAssertNil(KeyMap.offset(for: KeyMap.isoGrave, scale: major))                                // flag off: silent
        let penta = Scale.find("minor-pentatonic")!               // 0 3 5 7 10
        XCTAssertEqual(KeyMap.offset(for: KeyMap.isoGrave, scale: penta, isoKeys: true), -2)           // Bb below
        XCTAssertEqual(penta.offset(step: -1), -2)
        XCTAssertEqual(penta.offset(step: -5), -12)
        XCTAssertEqual(penta.offset(step: -6), -14)
    }

    func testLetters() {
        XCTAssertNil(KeyMap.label(forOffset: -1))
        XCTAssertEqual(KeyMap.label(forOffset: -1, isoKeys: true), "`")
        XCTAssertEqual(KeyMap.label(forOffset: 18, isoKeys: true), "]")
        XCTAssertEqual(KeyMap.label(forOffset: 19, isoKeys: true), "\\")
        XCTAssertNil(KeyMap.label(forOffset: 18))
        let major = Scale.find("major-ionian")!
        XCTAssertNil(major.letterStep(for: 59, base: 60, isoKeys: false))
        XCTAssertEqual(major.letterStep(for: 59, base: 60, isoKeys: true), -1)
        XCTAssertEqual(KeyMap.scaleLabel(step: -1), "`")
        XCTAssertEqual(KeyMap.scaleLabel(step: 11), "\\")
        XCTAssertNil(KeyMap.scaleLabel(step: 12))
        XCTAssertEqual(KeyMap.scaleLabel(step: 10), "'")
        XCTAssertEqual(major.letterStep(for: 60, base: 60, isoKeys: true), 0)
    }

    @MainActor func testEngine() {
        let piano = PianoEngine()
        let flags = ExperimentalFlags.shared
        let savedFlag = flags.isOn(.isoKeys)
        let saved = (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose)
        let savedOctave = piano.octaveShift
        defer {
            flags.set(.isoKeys, savedFlag)
            (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        piano.settings.touchMode = false
        piano.settings.keyboardRange = KeyboardRange.wide.rawValue
        piano.settings.scaleID = ""
        piano.settings.transpose = 0
        piano.octaveShift = 0                                          // base 60
        let keys = KeyMap.isoTracked

        flags.set(.isoKeys, false)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [])                          // flag off: nothing plays
        for c in keys { piano.handleKeyUp(c) }

        flags.set(.isoKeys, true)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [59, 78, 79])                // B2, F#4, G4 at the default octave
        for c in keys { piano.handleKeyUp(c) }
        XCTAssertEqual(piano.activeNotes, [])                          // no stuck notes

        piano.octaveShift = 1                                          // octave shift moves them
        piano.handleKeyDown(KeyMap.isoGrave)
        XCTAssertEqual(piano.activeNotes, [71])
        piano.octaveShift = -1                                         // stored per key: release still works after a shift
        piano.handleKeyUp(KeyMap.isoGrave)
        XCTAssertEqual(piano.activeNotes, [])

        piano.settings.transpose = 2                                   // transpose applies to the sounding pitch
        piano.octaveShift = 0
        piano.handleKeyDown(KeyMap.isoBackslash)
        XCTAssertEqual(piano.soundingName(79), piano.noteName(81))
        piano.handleKeyUp(KeyMap.isoBackslash)
        piano.settings.transpose = 0

        // Range limits: top range C7 to C8 (base 108): ] = 126 and \ = 127 are above C8 and silent; ` = 107 plays.
        piano.octaveShift = 4
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [107])
        for c in keys { piano.handleKeyUp(c) }
        // Bottom: base 0 (C-2): ` = -1 is silent.
        piano.octaveShift = -5
        piano.handleKeyDown(KeyMap.isoGrave)
        XCTAssertEqual(piano.activeNotes, [])
        piano.handleKeyUp(KeyMap.isoGrave)

        // Scale on: C major, base 60: ` = B2 (59), ] silent, \ = step 11 = G4 (79).
        piano.octaveShift = 0
        piano.settings.scaleID = "major-ionian"
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [59, 79])
        for c in keys { piano.handleKeyUp(c) }
        flags.set(.isoKeys, false)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [])
        for c in keys { piano.handleKeyUp(c) }
    }
}
