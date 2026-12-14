import XCTest
@testable import macPiano

// Round 61: keyboard range setting (112 / 88 keys + extra), dark extra keys, top octave range C7 to C8.
final class KeyboardRangeTests: XCTestCase {
    func testRangesAndCounts() {
        XCTAssertEqual(KeyboardRange.default, .wide)
        XCTAssertEqual(KeyboardRange.wide.highest, 120)
        XCTAssertEqual(KeyboardRange.standard.highest, 96)
        XCTAssertEqual(KeyboardRange.standard.coreCount, 88)
        XCTAssertEqual(KeyboardRange.wide.coreCount, 112)
        XCTAssertEqual(KeyboardRange.standard.coreCount + KeyboardRange.standard.extraCount, 97)
        XCTAssertEqual(KeyboardRange.wide.maxOctaveShift, 4)       // base 108 = C7, top key 120 = C8
        XCTAssertEqual(KeyboardRange.standard.maxOctaveShift, 2)   // base 84, top key 96
    }

    func testExtraWhiteKeysAreTheFiveLowestWhites() {
        let extras = (0...127).filter { KeyboardRange.isExtraWhite($0) }
        XCTAssertEqual(extras, [0, 2, 4, 5, 7])                    // C D E F G of C-2; the sharps stay black
        XCTAssertFalse(KeyboardRange.isExtraWhite(1))
        XCTAssertFalse(KeyboardRange.isExtraWhite(9))              // A-2 starts the core
    }

    func testContainsAndTopNote() {
        XCTAssertTrue(KeyboardRange.wide.contains(120))
        XCTAssertFalse(KeyboardRange.wide.contains(121))           // D8 has no key
        XCTAssertFalse(KeyboardRange.standard.contains(97))
        XCTAssertEqual(KeyboardRange.wide.topNote(base: 96), 113)  // other ranges: C to F
        XCTAssertEqual(KeyboardRange.wide.topNote(base: 108), 120) // top range: C7 to C8
        XCTAssertEqual(KeyboardRange.standard.topNote(base: 84), 96)
        XCTAssertEqual(KeyboardRange.standard.topNote(base: 72), 89)
    }

    func testDisplayStartNeverLeavesTheKeyboard() {
        for r in KeyboardRange.allCases {
            for shift in -4...4 {
                let base = 60 + 12 * shift
                let s = r.displayStart(base: base)
                XCTAssertGreaterThanOrEqual(s, 0)
                XCTAssertLessThanOrEqual(s + 60, r.highest)
            }
        }
        XCTAssertEqual(KeyboardRange.wide.displayStart(base: 12), 0)    // lowest range: keyboard starts at C-2, extras visible
        XCTAssertEqual(KeyboardRange.wide.displayStart(base: 108), 60)
    }

    // The A key (base) always lands on a visible key and every letter that has a note is on the keyboard.
    func testNoReachableNoteIsOffScreen() {
        for r in KeyboardRange.allCases {
            for shift in -4...r.maxOctaveShift {
                let base = 60 + 12 * shift
                let start = r.displayStart(base: base)
                let visible = start...min(start + 60, r.highest)
                XCTAssertGreaterThanOrEqual(base, KeyboardRange.lowestBase)
                for off in 0...17 {
                    let n = base + off
                    if r.contains(n) { XCTAssertTrue(visible.contains(n), "range \(r) base \(base) offset \(off)") }
                }
            }
        }
    }

    @MainActor func testEngineClampsOctaveAndSilencesKeysAboveTheTop() {
        let piano = PianoEngine()
        let saved = (piano.settings.keyboardRange, piano.settings.octaveRange, piano.settings.scaleID, piano.settings.touchMode)
        let savedOctave = piano.octaveShift
        defer {
            (piano.settings.keyboardRange, piano.settings.octaveRange, piano.settings.scaleID, piano.settings.touchMode) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        piano.settings.touchMode = false
        piano.settings.scaleID = ""
        piano.settings.octaveRange = 4

        // Wide: the + button stops at the top range (base C7 = 108), which ends on C8.
        piano.settings.keyboardRange = KeyboardRange.wide.rawValue
        piano.octaveShift = 0
        for _ in 0..<10 { piano.shiftOctave(1) }
        XCTAssertEqual(piano.octaveShift, 4)
        XCTAssertEqual(piano.baseNote, 108)
        XCTAssertEqual(piano.octaveLabel, piano.noteName(108) + " to " + piano.noteName(120))
        XCTAssertEqual(piano.displayStart, 60)
        // K (C8) plays; L ; ' and the black O P (C#8 D8 D#8 E8 F8) are silent.
        for code in [UInt16(40), 31, 37, 35, 41, 39] { piano.handleKeyDown(code) }
        XCTAssertEqual(piano.activeNotes, [120])
        for code in [UInt16(40), 31, 37, 35, 41, 39] { piano.handleKeyUp(code) }
        piano.panic()
        // Lowest range: the A key is C-1 and the keyboard still starts at C-2 (the extra keys are visible).
        for _ in 0..<12 { piano.shiftOctave(-1) }
        XCTAssertEqual(piano.octaveShift, -4)
        XCTAssertEqual(piano.baseNote, 12)
        XCTAssertEqual(piano.displayStart, 0)

        // Standard (88): the top range is one octave lower and switching clamps the current octave.
        piano.octaveShift = 4
        piano.settings.keyboardRange = KeyboardRange.standard.rawValue
        piano.keyboardRangeChanged()
        XCTAssertEqual(piano.octaveShift, 2)
        for _ in 0..<10 { piano.shiftOctave(1) }
        XCTAssertEqual(piano.baseNote, 84)
        XCTAssertEqual(piano.octaveLabel, piano.noteName(84) + " to " + piano.noteName(96))
        for code in [UInt16(40), 37] { piano.handleKeyDown(code) }   // K = 96 plays, L = 98 does not
        XCTAssertEqual(piano.activeNotes, [96])
        for code in [UInt16(40), 37] { piano.handleKeyUp(code) }
    }

    @MainActor func testScaleModeNotesAboveTheTopAreSilent() {
        let piano = PianoEngine()
        let saved = (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode)
        let savedOctave = piano.octaveShift
        defer { (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode) = saved; piano.octaveShift = savedOctave; piano.panic() }
        piano.settings.touchMode = false
        piano.settings.keyboardRange = KeyboardRange.wide.rawValue
        piano.settings.scaleID = "major-ionian"
        piano.octaveShift = 4                                        // base 108; Ionian: A C8? steps 0...6 = 108...119, step 7 = 120
        for code in KeyMap.scaleRow { piano.handleKeyDown(code) }
        XCTAssertTrue(piano.activeNotes.allSatisfy { $0 <= 120 })
        XCTAssertEqual(piano.activeNotes.max(), 120)
        XCTAssertEqual(piano.activeNotes.count, 8)                   // steps 8, 9, 10 (D8 E8 F8) are silent
        for code in KeyMap.scaleRow { piano.handleKeyUp(code) }
    }
}
