import XCTest
@testable import macPiano

// Round 61: keyboard range setting (112 / 88 keys + extra), dark extra keys, top octave range C7 to C8.
final class KeyboardRangeTests: XCTestCase {
    func testRangesAndCounts() {
        XCTAssertEqual(KeyboardRange.default, .wide)
        XCTAssertEqual(KeyboardRange.wide.highest, 120)
        XCTAssertEqual(KeyboardRange.standard.highest, 108)      // C8 in scientific pitch = C7 in app naming
        XCTAssertEqual(KeyboardRange.standard.coreStart, 21)       // A0 in scientific pitch = real piano pitch
        XCTAssertEqual(KeyboardRange.standard.lowest, 12)
        XCTAssertEqual(KeyboardRange.wide.lowest, 0)
        XCTAssertEqual(KeyboardRange.standard.coreCount, 88)
        XCTAssertEqual(KeyboardRange.wide.coreCount, 112)
        XCTAssertEqual(KeyboardRange.standard.coreCount + KeyboardRange.standard.extraCount, 97)
        XCTAssertEqual(KeyboardRange.wide.maxOctaveShift, 4)       // base 108 = C7, top key 120 = C8
        XCTAssertEqual(KeyboardRange.standard.maxOctaveShift, 3)   // base 96 = C6, top key 108 = C7
    }

    func testNoDarkKeysInScaleMode() {
        for r in [KeyboardRange.wide, KeyboardRange.standard] {
            for n in 0...127 {
                XCTAssertFalse(r.drawsDark(n, scaleOn: true))                       // scale on: every key is plain white
                XCTAssertEqual(r.drawsDark(n, scaleOn: false), r.isExtraWhite(n))   // scale off: the extra keys stay dark
            }
        }
    }

    func testExtraWhiteKeysAreTheFiveLowestWhites() {
        let w = KeyboardRange.wide
        XCTAssertEqual((0...127).filter { w.isExtraWhite($0) }, [0, 2, 4, 5, 7])   // C D E F G of C-2; the sharps stay black
        XCTAssertFalse(w.isExtraWhite(1))
        XCTAssertFalse(w.isExtraWhite(9))                          // A-2 starts the core
        let s = KeyboardRange.standard
        XCTAssertEqual((0...127).filter { s.isExtraWhite($0) }, [12, 14, 16, 17, 19])   // C D E F G of C-1
        XCTAssertFalse(s.isExtraWhite(13))
        XCTAssertFalse(s.isExtraWhite(21))                         // A-1 (A0) starts the core
        XCTAssertEqual(s.extraCount, 9)
        XCTAssertEqual(w.extraCount, 9)
    }

    func testContainsAndTopNote() {
        XCTAssertTrue(KeyboardRange.wide.contains(120))
        XCTAssertFalse(KeyboardRange.wide.contains(121))           // D8 has no key
        XCTAssertFalse(KeyboardRange.standard.contains(109))
        XCTAssertTrue(KeyboardRange.standard.contains(108))
        XCTAssertTrue(KeyboardRange.standard.contains(12))
        XCTAssertFalse(KeyboardRange.standard.contains(11))        // nothing below the first extra key
        XCTAssertEqual(KeyboardRange.wide.topNote(base: 96), 113)  // other ranges: C to F
        XCTAssertEqual(KeyboardRange.wide.topNote(base: 108), 120) // top range: C7 to C8
        XCTAssertEqual(KeyboardRange.standard.topNote(base: 96), 108)   // top range: C6 to C7
        XCTAssertEqual(KeyboardRange.standard.topNote(base: 84), 101)
    }

    func testDisplayStartNeverLeavesTheKeyboard() {
        for r in KeyboardRange.allCases {
            for shift in -4...4 {
                let base = 60 + 12 * shift
                let s = r.displayStart(base: base)
                XCTAssertGreaterThanOrEqual(s, r.lowest)
                XCTAssertLessThanOrEqual(s + 60, r.highest)
            }
        }
        XCTAssertEqual(KeyboardRange.wide.displayStart(base: 12), 0)    // lowest range: keyboard starts at C-2, extras visible
        XCTAssertEqual(KeyboardRange.wide.displayStart(base: 108), 60)
        XCTAssertEqual(KeyboardRange.standard.displayStart(base: 12), 12)   // lowest range: starts at the first extra key (C-1)
        XCTAssertEqual(KeyboardRange.standard.displayStart(base: 96), 48)
    }

    // The A key (base) always lands on a visible key and every letter that has a note is on the keyboard.
    func testNoReachableNoteIsOffScreen() {
        for r in KeyboardRange.allCases {
            for shift in r.minOctaveShift(limit: 4)...r.maxOctaveShift {
                let base = 60 + 12 * shift
                let start = r.displayStart(base: base)
                let visible = start...min(start + 60, r.highest)
                XCTAssertGreaterThanOrEqual(base, r.lowest)
                for off in 0...17 {
                    let n = base + off
                    if r.contains(n) { XCTAssertTrue(visible.contains(n), "range \(r) base \(base) offset \(off)") }
                }
            }
        }
    }

    @MainActor func testEngineClampsOctaveAndSilencesKeysAboveTheTop() {
        let piano = PianoEngine()
        piano.keyboards = .ansi()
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
        XCTAssertEqual(piano.octaveLabel, piano.soundingName(108) + " to " + piano.soundingName(120))
        XCTAssertEqual(piano.displayStart, 60)
        // K (C8) plays; L ; ' and the black O P (C#8 D8 D#8 E8 F8) are silent.
        for code in [UInt16(40), 31, 37, 35, 41, 39] { piano.handleKeyDown(code) }
        XCTAssertEqual(piano.activeNotes, [120])
        for code in [UInt16(40), 31, 37, 35, 41, 39] { piano.handleKeyUp(code) }
        piano.panic()
        // Lowest range: C-2 to F-1 (base MIDI 0, shift -5); every key of it (0...17) is on screen and plays.
        for _ in 0..<12 { piano.shiftOctave(-1) }
        XCTAssertEqual(piano.octaveShift, -5)
        XCTAssertEqual(piano.baseNote, 0)
        XCTAssertEqual(piano.octaveLabel, piano.soundingName(0) + " to " + piano.soundingName(17))
        XCTAssertEqual(piano.displayStart, 0)
        for code in [UInt16(0), 2, 5] { piano.handleKeyDown(code) }   // A D G = C-2 E-2 G-2
        XCTAssertEqual(piano.activeNotes, [0, 4, 7])
        for code in [UInt16(0), 2, 5] { piano.handleKeyUp(code) }
        piano.panic()
        // One octave up is C-1 to F0 (base 12) as before; a smaller Settings limit keeps C-2 out of reach.
        piano.shiftOctave(1)
        XCTAssertEqual(piano.baseNote, 12)
        piano.settings.octaveRange = 2
        for _ in 0..<12 { piano.shiftOctave(-1) }
        XCTAssertEqual(piano.octaveShift, -2)
        piano.settings.octaveRange = 4
        for _ in 0..<12 { piano.shiftOctave(-1) }
        XCTAssertEqual(piano.octaveShift, -5)

        // Standard (88, real piano pitch): the top range is one octave lower (C6 to C7), switching clamps the current octave.
        piano.octaveShift = 4
        piano.settings.keyboardRange = KeyboardRange.standard.rawValue
        piano.keyboardRangeChanged()
        XCTAssertEqual(piano.octaveShift, 3)
        for _ in 0..<10 { piano.shiftOctave(1) }
        XCTAssertEqual(piano.baseNote, 96)
        XCTAssertEqual(piano.octaveLabel, piano.soundingName(96) + " to " + piano.soundingName(108))
        XCTAssertEqual(piano.displayStart, 48)
        for code in [UInt16(40), 37] { piano.handleKeyDown(code) }   // K = 108 plays, L = 110 does not
        XCTAssertEqual(piano.activeNotes, [108])
        for code in [UInt16(40), 37] { piano.handleKeyUp(code) }
        piano.panic()
        // Lowest range never goes below MIDI 12, and the keyboard starts at the first extra key.
        for _ in 0..<12 { piano.shiftOctave(-1) }
        XCTAssertEqual(piano.baseNote, 12)
        XCTAssertEqual(piano.displayStart, 12)
    }

    @MainActor func testScaleModeNotesAboveTheTopAreSilent() {
        let piano = PianoEngine()
        piano.keyboards = .ansi()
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
