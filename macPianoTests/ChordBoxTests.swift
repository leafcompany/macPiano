import XCTest
import SwiftUI
@testable import macPiano

// A long chord name is drawn smaller to fit; the box (and with it the window's minimum height) must not change.
final class ChordBoxTests: XCTestCase {
    static let long = [60, 61, 62, 63, 64, 65, 66, 67]     // C to G chromatic: Cadd9add11(b9,#9,#11)

    static let longest = [3, 13, 14, 4, 7, 8, 9, 10].map { $0 + 48 }   // the longest name there is: A♭maj9sus4(♭9,♯11,♭13)/E♭

    @MainActor private func heights(_ notes: [Int]) -> (box: CGFloat, window: CGFloat) {
        let piano = PianoEngine()
        piano.setVolume(0)
        for n in notes { piano.noteOn(n) }
        defer { piano.panic() }
        let box = NSHostingView(rootView: ChordBox(piano: piano, notes: piano.noteState).frame(width: 218))
        let window = NSHostingView(rootView: ContentView(piano: piano).frame(width: 1200))
        return (box.fittingSize.height, window.fittingSize.height)
    }

    @MainActor func testHeightIsTheSameForEveryChordName() {
        let empty = heights([])
        for notes in [[60, 64, 67], [60, 64, 67, 71], ChordBoxTests.long, ChordBoxTests.longest, Array(60...71)] {
            let h = heights(notes)
            XCTAssertEqual(h.box, empty.box, accuracy: 0.01, "\(notes)")
            XCTAssertEqual(h.window, empty.window, accuracy: 0.01, "\(notes)")
        }
    }

    // All 12 notes: every note is an equally good root, so no name is better than another (and none is shown).
    func testTwelveNotesHaveNoName() {
        XCTAssertNotNil(ChordNamer.name(notes: ChordBoxTests.long, major7Style: 0))
        XCTAssertNil(ChordNamer.name(notes: Array(60...71), major7Style: 0))
    }
}
