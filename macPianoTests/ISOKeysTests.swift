import SwiftUI
import XCTest
@testable import macPiano

// The extra keys of ISO keyboards: ` = B below, ] = F# above the ' key's F, \ = G above that.
final class ISOKeysTests: XCTestCase {
    func testChromaticMapping() {
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.grave, scale: nil), nil)                       // off: unmapped
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.grave, scale: nil, extra: .iso), -1)         // B below the C
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.rightBracket, scale: nil, extra: .iso), 18)  // F# above the ' key's F (17)
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.backslash, scale: nil, extra: .iso), 19)     // G
        XCTAssertEqual(KeyMap.offset(for: 39, scale: nil, extra: .iso), 17)                      // ' unchanged
        XCTAssertFalse(KeyMap.isNoteKey(ExtraKeys.backslash))
        XCTAssertTrue(KeyMap.isNoteKey(ExtraKeys.backslash, extra: .iso))
        XCTAssertEqual(Set(ExtraKeys.iso.notes.keys).intersection(KeyMap.tracked), [])                 // no clash with an existing key
    }

    func testPolicy() {
        for code in ExtraKeys.iso.codes {
            XCTAssertFalse(KeyInputPolicy.isActiveKey(code, sustainKey: 0))
            XCTAssertTrue(KeyInputPolicy.isActiveKey(code, sustainKey: 0, extra: .iso))
        }
    }

    func testScaleMapping() {
        let major = Scale.find("major-ionian")!                   // C D E F G A B
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.grave, scale: major, extra: .iso), -1)          // B below
        XCTAssertEqual(KeyMap.offset(for: 39, scale: major, extra: .iso), 17)                        // ' = step 10 = F next octave
        XCTAssertNil(KeyMap.offset(for: ExtraKeys.rightBracket, scale: major, extra: .iso))         // ] is silent in scale mode (white keys only)
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.backslash, scale: major, extra: .iso), 19)       // step 11 = G, the degree right after '
        XCTAssertNil(KeyMap.offset(for: ExtraKeys.grave, scale: major))                                // flag off: silent
        let penta = Scale.find("minor-pentatonic")!               // 0 3 5 7 10
        XCTAssertEqual(KeyMap.offset(for: ExtraKeys.grave, scale: penta, extra: .iso), -2)           // Bb below
        XCTAssertEqual(penta.offset(step: -1), -2)
        XCTAssertEqual(penta.offset(step: -5), -12)
        XCTAssertEqual(penta.offset(step: -6), -14)
    }

    func testLetters() {
        XCTAssertNil(KeyMap.label(forOffset: -1))
        XCTAssertEqual(KeyMap.label(forOffset: -1, extra: .iso), "`")
        XCTAssertEqual(KeyMap.label(forOffset: 18, extra: .iso), "]")
        XCTAssertEqual(KeyMap.label(forOffset: 19, extra: .iso), "\\")
        XCTAssertNil(KeyMap.label(forOffset: 18))
        let major = Scale.find("major-ionian")!
        XCTAssertNil(major.letterStep(for: 59, base: 60, extra: .none))
        XCTAssertEqual(major.letterStep(for: 59, base: 60, extra: .iso), -1)
        XCTAssertEqual(KeyMap.scaleLabel(step: -1, extra: .iso), "`")
        XCTAssertEqual(KeyMap.scaleLabel(step: 11, extra: .iso), "\\")
        XCTAssertNil(KeyMap.scaleLabel(step: 12, extra: .iso))
        XCTAssertEqual(KeyMap.scaleLabel(step: 10, extra: .iso), "'")
        XCTAssertEqual(major.letterStep(for: 60, base: 60, extra: .iso), 0)
    }

    // C to F, and C to G with the extra key of ISO and JIS keyboards.
    @MainActor func testOctaveRangeText() {
        let piano = PianoEngine(), s = piano.settings
        let keyboards = KeyboardTypes(defaults: MemoryDefaults(), number: 92)
        piano.keyboards = keyboards
        let saved = (s.keyboardRange, s.scaleID, s.touchMode, s.transpose, s.middleC, s.accidentals), savedOctave = piano.octaveShift
        defer {
            (s.keyboardRange, s.scaleID, s.touchMode, s.transpose, s.middleC, s.accidentals) = saved
            piano.octaveShift = savedOctave
        }
        s.touchMode = false; s.scaleID = ""; s.middleC = 3; s.accidentals = 0
        let expected: [(KeyboardRange, Int, Int, String, String)] = [   // range, octave, transpose, ANSI, ISO and JIS
            (.wide, 0, 0, "C3 to F4", "C3 to G4"),
            (.wide, 0, 4, "E3 to A4", "E3 to B4"),
            (.wide, 3, 0, "C6 to F7", "C6 to G7"),
            (.wide, 4, 0, "C7 to C8", "C7 to C8"),                       // the keyboard ends at C8
            (.wide, -5, 0, "C-2 to F-1", "C-2 to G-1"),
            (.standard, 2, 0, "C5 to F6", "C5 to G6"),
            (.standard, 3, 0, "C6 to C7", "C6 to C7"),
        ]
        for (range, octave, transpose, ansi, extra) in expected {
            s.keyboardRange = range.rawValue; s.transpose = transpose; piano.octaveShift = octave
            for (type, text) in [(KeyboardType.ansi, ansi), (.iso, extra), (.jis, extra)] {
                keyboards.setChoice(type.rawValue, of: keyboards.activeID)
                XCTAssertEqual(piano.octaveLabel, text, "\(type)")
            }
        }
    }

    // With a scale on, the text ends at the note the last key really plays: compared with pressing every key.
    @MainActor func testOctaveRangeTextWithScales() {
        let piano = PianoEngine(), s = piano.settings
        let keyboards = KeyboardTypes(defaults: MemoryDefaults(), number: 92)
        piano.keyboards = keyboards
        let saved = (s.keyboardRange, s.scaleID, s.touchMode, s.transpose, s.middleC, s.accidentals), savedOctave = piano.octaveShift
        defer {
            (s.keyboardRange, s.scaleID, s.touchMode, s.transpose, s.middleC, s.accidentals) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        s.touchMode = false; s.middleC = 3; s.accidentals = 0; s.transpose = 0
        let keys = Array(KeyMap.notes.keys) + [ExtraKeys.rightBracket, ExtraKeys.backslash]
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        var ranges: Set<[Int]> = []
        for range in [KeyboardRange.wide, .standard] {
            s.keyboardRange = range.rawValue
            for octave in range.minOctaveShift(limit: 4)...range.maxOctaveShift {
                piano.octaveShift = octave
                for type in [KeyboardType.ansi, .iso, .jis] {
                    keyboards.setChoice(type.rawValue, of: keyboards.activeID)
                    for scale in Scale.all {
                        s.scaleID = scale.id
                        for c in keys { piano.handleKeyDown(c) }
                        let low = piano.activeNotes.min() ?? 0, high = piano.activeNotes.max() ?? 0
                        for c in keys { piano.handleKeyUp(c) }
                        XCTAssertEqual(piano.octaveLabel, piano.soundingName(low) + " to " + piano.soundingName(high), "\(scale.name) \(type) \(octave)")
                        ranges.insert([low, high])
                    }
                }
            }
        }
        // Every text, with every Transpose, in flats and sharps, fits in the 80 pt of the label, so the buttons never move.
        var widest = (0.0, "")
        for r in ranges {
            for (transpose, sharps) in (-12...12).flatMap({ [($0, false), ($0, true)] }) {
                let text = r.map { PianoEngine.noteName($0 + transpose, sharps: sharps) }.joined(separator: " to ")
                let width = (text as NSString).size(withAttributes: [.font: font]).width
                if width > widest.0 { widest = (width, text) }
            }
        }
        let drawn = NSHostingView(rootView: Text(widest.1).monospacedDigit().fixedSize()).fittingSize.width
        XCTAssertLessThanOrEqual(drawn, 80, widest.1)
        s.keyboardRange = KeyboardRange.wide.rawValue; piano.octaveShift = 0; s.transpose = 0; s.accidentals = 0
        for (id, ansi, extra) in [("major-ionian", "C3 to F4", "C3 to G4"), ("major-pentatonic", "C3 to C5", "C3 to D5"),
                                  ("minor-pentatonic", "C3 to C5", "C3 to E♭5")] {
            s.scaleID = id
            keyboards.setChoice(KeyboardType.ansi.rawValue, of: keyboards.activeID)
            XCTAssertEqual(piano.octaveLabel, ansi)
            keyboards.setChoice(KeyboardType.iso.rawValue, of: keyboards.activeID)
            XCTAssertEqual(piano.octaveLabel, extra)
        }
    }

    @MainActor func testEngine() {
        let piano = PianoEngine()
        let keyboards = KeyboardTypes(defaults: MemoryDefaults(), number: 92)
        piano.keyboards = keyboards
        let saved = (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose)
        let savedOctave = piano.octaveShift
        defer {
            (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        piano.settings.touchMode = false
        piano.settings.keyboardRange = KeyboardRange.wide.rawValue
        piano.settings.scaleID = ""
        piano.settings.transpose = 0
        piano.octaveShift = 0                                          // base 60
        let keys = ExtraKeys.iso.codes

        keyboards.setChoice(KeyboardType.ansi.rawValue, of: keyboards.activeID)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [])                          // ANSI: nothing plays
        for c in keys { piano.handleKeyUp(c) }

        keyboards.setChoice(KeyboardType.iso.rawValue, of: keyboards.activeID)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [59, 78, 79])                // B2, F#4, G4 at the default octave
        for c in keys { piano.handleKeyUp(c) }
        XCTAssertEqual(piano.activeNotes, [])                          // no stuck notes

        piano.octaveShift = 1                                          // octave shift moves them
        piano.handleKeyDown(ExtraKeys.grave)
        XCTAssertEqual(piano.activeNotes, [71])
        piano.octaveShift = -1                                         // stored per key: release still works after a shift
        piano.handleKeyUp(ExtraKeys.grave)
        XCTAssertEqual(piano.activeNotes, [])

        piano.settings.transpose = 2                                   // transpose applies to the sounding pitch
        piano.octaveShift = 0
        piano.handleKeyDown(ExtraKeys.backslash)
        XCTAssertEqual(piano.soundingName(79), piano.noteName(81))
        piano.handleKeyUp(ExtraKeys.backslash)
        piano.settings.transpose = 0

        // Range limits: top range C7 to C8 (base 108): ] = 126 and \ = 127 are above C8 and silent; ` = 107 plays.
        piano.octaveShift = 4
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [107])
        for c in keys { piano.handleKeyUp(c) }
        // Bottom: base 0 (C-2): ` = -1 is silent.
        piano.octaveShift = -5
        piano.handleKeyDown(ExtraKeys.grave)
        XCTAssertEqual(piano.activeNotes, [])
        piano.handleKeyUp(ExtraKeys.grave)

        // Scale on: C major, base 60: ` = B2 (59), ] silent, \ = step 11 = G4 (79).
        piano.octaveShift = 0
        piano.settings.scaleID = "major-ionian"
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [59, 79])
        for c in keys { piano.handleKeyUp(c) }
        keyboards.setChoice(KeyboardType.ansi.rawValue, of: keyboards.activeID)
        for c in keys { piano.handleKeyDown(c) }
        XCTAssertEqual(piano.activeNotes, [])
        for c in keys { piano.handleKeyUp(c) }
    }
}
