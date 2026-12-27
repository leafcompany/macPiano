import XCTest
@testable import macPiano

final class ChordMemoryTests: XCTestCase {
    private func arpeggio(_ m: inout ChordMemory, _ notes: [Int], pedal: Bool, locked: Bool = false, at start: TimeInterval = 0, step: TimeInterval = 0.3) {
        for (i, n) in notes.enumerated() {
            let t = start + Double(i) * step
            m.noteOn(n, pitch: n, pedalDown: pedal, locked: locked, now: t)
            m.noteOff(n, pedalDown: pedal, now: t + step / 2)
        }
    }
    private func name(_ m: ChordMemory) -> String? { return ChordNamer.name(notes: Array(m.pitches), major7Style: 1, sharps: false) }

    func testArpeggioWithSustainNamesTheChord() {
        var m = ChordMemory()
        arpeggio(&m, [60, 64, 67, 71], pedal: true)
        XCTAssertEqual(m.pitches, [60, 64, 67, 71])
        XCTAssertEqual(name(m), ChordNamer.name(notes: [60, 64, 67, 71], major7Style: 1, sharps: false))
        XCTAssertNotNil(name(m))
        m.pedalUp()
        XCTAssertEqual(m.pitches, [])
        XCTAssertNil(name(m))
    }

    func testHeldNoteSurvivesThePedalRelease() {
        var m = ChordMemory()
        arpeggio(&m, [60, 64], pedal: true)
        m.noteOn(67, pitch: 67, pedalDown: true, locked: false, now: 1)
        m.pedalUp()
        XCTAssertEqual(m.pitches, [67])
        m.noteOff(67, pedalDown: false, now: 2)
        XCTAssertEqual(m.pitches, [])
    }

    func testWithoutSustainOnlyHeldNotesCount() {
        var m = ChordMemory()
        arpeggio(&m, [60, 64, 67, 71], pedal: false)
        XCTAssertEqual(m.pitches, [])
    }

    func testSustainHeldByHandNeverStartsANewChordByItself() {
        var m = ChordMemory()
        arpeggio(&m, [60, 64], pedal: true)
        arpeggio(&m, [67, 71], pedal: true, at: 30)
        XCTAssertEqual(m.pitches, [60, 64, 67, 71])
    }

    func testLockedSustainStartsANewChordAfterAPause() {
        var m = ChordMemory()
        arpeggio(&m, [60, 64, 67, 71], pedal: true, locked: true)
        XCTAssertEqual(m.pitches, [60, 64, 67, 71])                 // stays readable while nothing is played
        arpeggio(&m, [65, 69, 72], pedal: true, locked: true, at: 5)
        XCTAssertEqual(m.pitches, [65, 69, 72])
        m.noteOn(48, pitch: 48, pedalDown: true, locked: true, now: 6.5)
        m.noteOn(52, pitch: 52, pedalDown: true, locked: true, now: 9) // a key was held through the pause: same chord
        XCTAssertTrue(m.pitches.isSuperset(of: [48, 52]))
    }

    func testStrikingAKeyAgainAfterTransposeKeepsTheOldRingingPitch() {
        var m = ChordMemory()
        m.noteOn(60, pitch: 60, pedalDown: true, locked: false, now: 0)
        m.noteOn(60, pitch: 62, pedalDown: true, locked: false, now: 1)
        XCTAssertEqual(m.pitches, [60, 62])
    }

    // Through the real engine: every pedal source, octave change, transpose, panic, focus loss.
    @MainActor func testEngine() {
        let piano = PianoEngine()
        let saved = (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose, piano.settings.sustainKey)
        piano.setVolume(0)
        defer {
            piano.panic()
            (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose, piano.settings.sustainKey) = saved
        }
        piano.settings.touchMode = false
        piano.settings.scaleID = ""
        piano.settings.transpose = 0
        piano.settings.sustainKey = 0
        piano.octaveShift = 0
        func arp() { for c in [0, 2, 5, 38] as [UInt16] { piano.handleKeyDown(c); piano.handleKeyUp(c) } }   // A D G J = C E G B
        func pitches() -> Set<Int> { return piano.noteState.chord.pitches }

        arp()
        XCTAssertNil(piano.chordName)                                 // no sustain: as before
        let sources: [(down: () -> Void, up: () -> Void)] = [
            ({ piano.handleKeyDown(KeyMap.sustain) }, { piano.handleKeyUp(KeyMap.sustain) }),
            ({ piano.setPedalLocked(true) }, { piano.setPedalLocked(false) }),
            ({ piano.setPedalMouse(true) }, { piano.setPedalMouse(false) }),
            ({ piano.handleMIDI(0xB0, 64, 127) }, { piano.handleMIDI(0xB0, 64, 0) }),
        ]
        for s in sources {
            s.down()
            arp()
            XCTAssertEqual(pitches(), [60, 64, 67, 71])
            XCTAssertNotNil(piano.chordName)
            XCTAssertEqual(piano.activeNotes, [])                     // the lit keys are unchanged: only held keys
            s.up()
            XCTAssertNil(piano.chordName)
        }

        // Every note source.
        piano.setPedalMouse(true)
        piano.handleMIDI(0x90, 60, 90); piano.handleMIDI(0x80, 60, 0)
        piano.mouseTo(64); piano.mouseTo(nil)
        piano.touchTo(1, note: 67); piano.touchEnded(1)
        XCTAssertEqual(pitches(), [60, 64, 67])
        // Octave and transpose changes do not rename what is ringing.
        piano.octaveShift = 1
        piano.settings.transpose = 3
        XCTAssertEqual(pitches(), [60, 64, 67])
        piano.panic()
        XCTAssertEqual(pitches(), [])

        piano.setPedalLocked(true)
        piano.noteOn(60); piano.noteOff(60)
        piano.panic(keepLock: true)                                   // switching to another app
        XCTAssertEqual(pitches(), [])
    }
}
