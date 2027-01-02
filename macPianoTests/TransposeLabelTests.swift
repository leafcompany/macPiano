import XCTest
@testable import macPiano

// Display only: the C-key labels and the octave range text show the SOUNDING pitch (note + transpose).
final class TransposeLabelTests: XCTestCase {
    @MainActor private func withEngine(_ body: (PianoEngine) -> Void) {
        let piano = PianoEngine()
        piano.keyboards = .ansi()
        let s = piano.settings
        let saved = (s.transpose, s.middleC, s.accidentals, s.scaleID, s.touchMode, s.keyboardRange, s.octaveRange)
        let savedOctave = piano.octaveShift
        defer {
            (s.transpose, s.middleC, s.accidentals, s.scaleID, s.touchMode, s.keyboardRange, s.octaveRange) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        s.middleC = 3; s.accidentals = 0; s.scaleID = ""; s.touchMode = false
        s.keyboardRange = KeyboardRange.wide.rawValue; s.octaveRange = 4
        piano.octaveShift = 0
        body(piano)
    }

    @MainActor func testTransposeZeroLooksAsBefore() {
        withEngine { p in
            p.settings.transpose = 0
            XCTAssertEqual(p.octaveLabel, "C3 to F4")
            XCTAssertEqual(p.soundingName(48), "C2")
            XCTAssertEqual(p.soundingName(60), "C3")
        }
    }

    @MainActor func testPlusFourShowsEOnEveryCKeyAndRange() {
        withEngine { p in
            p.settings.transpose = 4
            XCTAssertEqual([48, 60, 72].map(p.soundingName), ["E2", "E3", "E4"])
            XCTAssertEqual(p.octaveLabel, "E3 to A4")
        }
    }

    @MainActor func testNegativeAndWrap() {
        withEngine { p in
            p.settings.transpose = -1
            XCTAssertEqual(p.soundingName(60), "B2")          // B of the octave below
            XCTAssertEqual(p.octaveLabel, "B2 to E4")
            p.settings.transpose = 11
            XCTAssertEqual(p.soundingName(60), "B3")
            XCTAssertEqual(p.octaveLabel, "B3 to E5")
            p.settings.transpose = 12
            XCTAssertEqual(p.soundingName(60), "C4")
        }
    }

    @MainActor func testMiddleCAndAccidentalsSettingsFollow() {
        withEngine { p in
            p.settings.transpose = 3
            XCTAssertEqual(p.soundingName(60), "E♭3")
            p.settings.accidentals = 1
            XCTAssertEqual(p.soundingName(60), "D♯3")
            p.settings.middleC = 4
            XCTAssertEqual(p.soundingName(60), "D♯4")
            XCTAssertEqual(p.octaveLabel, "D♯4 to G♯5")
        }
    }

    @MainActor func testScaleModeLabelsUnchanged() {
        withEngine { p in
            p.settings.scaleID = "lydian"
            p.settings.transpose = 4
            XCTAssertEqual(p.soundingName(48), "E2")
            XCTAssertEqual(p.octaveLabel, "E3 to B♭4")        // Lydian: the last key plays the raised fourth
        }
    }
}
