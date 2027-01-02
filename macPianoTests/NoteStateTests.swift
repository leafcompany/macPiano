import XCTest
@testable import macPiano

// The sound goes first and the screen follows: notes count at once, close notes are drawn together, and no light stays on.
final class NoteStateTests: XCTestCase {
    private func lit(_ s: NoteState) -> [Int] { return s.lights.indices.filter { s.lights[$0].on } }
    // Lets the screen follow: at least `t`, and longer (3 s at most) if the Mac was too busy to draw in that time.
    @MainActor private func wait(_ t: TimeInterval, until drawn: () -> Bool) {
        let end = Date() + 3
        RunLoop.main.run(until: Date() + t)
        while !drawn(), Date() < end { RunLoop.main.run(until: Date() + 0.01) }
    }

    func testDrawingWaitsForAQuietMomentButNotForever() throws {
        XCTAssertEqual(try XCTUnwrap(NoteState.wait(now: 10, first: 10, last: 10)), NoteState.quiet, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(NoteState.wait(now: 10.006, first: 10, last: 10.004)), 0.004, accuracy: 0.0001)
        XCTAssertNil(NoteState.wait(now: 10.006, first: 10, last: 10))
        XCTAssertNil(NoteState.wait(now: 10.014, first: 10, last: 10.0139))   // notes keep coming: drawn anyway
    }

    @MainActor func testNotesCountAtOnceAndTheScreenFollows() {
        let piano = PianoEngine()
        piano.setVolume(0)
        defer { piano.panic() }
        for n in [60, 64, 67] { piano.noteOn(n) }
        XCTAssertEqual(piano.activeNotes, [60, 64, 67])
        XCTAssertEqual(lit(piano.noteState), [])          // nothing was drawn between the notes
        wait(0.05) { !lit(piano.noteState).isEmpty }
        XCTAssertEqual(lit(piano.noteState), [60, 64, 67])
        XCTAssertEqual(piano.noteState.shownPitches, piano.noteState.chord.pitches)
        for n in [60, 64, 67] { piano.noteOff(n) }
        wait(0.05) { lit(piano.noteState).isEmpty }
        XCTAssertEqual(lit(piano.noteState), [])
        XCTAssertEqual(piano.noteState.shownPitches, [])
    }

    @MainActor func testAChordIsShownOnceNotNoteByNote() {
        let s = NoteState()
        var shown: [Set<Int>] = []
        let sub = s.$shownPitches.dropFirst().sink { shown.append($0) }
        for n in [60, 64, 67, 71] { s.chord.noteOn(n, pitch: n, pedalDown: false, locked: false, now: 0) }
        wait(0.05) { !shown.isEmpty }
        XCTAssertEqual(shown, [[60, 64, 67, 71]])
        sub.cancel()
    }

    @MainActor func testAVeryShortTapStillLightsItsKey() {
        let s = NoteState()
        s.active.insert(60); s.active.remove(60)
        s.show()
        XCTAssertEqual(lit(s), [60])
        s.active.insert(62); s.show()                     // another note right after it doesn't cut the light short
        XCTAssertEqual(lit(s), [60, 62])
        wait(0.06) { lit(s) == [62] }
        XCTAssertEqual(lit(s), [62])
    }

    @MainActor func testEverythingOffLeavesNoLight() {
        let piano = PianoEngine()
        piano.setVolume(0)
        for n in 40..<80 { piano.noteOn(n) }
        piano.panic()
        wait(0.08) { lit(piano.noteState).isEmpty }
        XCTAssertEqual(lit(piano.noteState), [])
        XCTAssertEqual(piano.noteState.shownPitches, [])
    }
}
