import XCTest
import SwiftUI
@testable import macPiano

// A long chord name is drawn smaller to fit; the box (and with it the window's minimum height) must not change.
final class ChordBoxTests: XCTestCase {
    static let long = [60, 61, 62, 63, 64, 65, 66, 67]     // C to G chromatic: C(9,11,♭9,♯9,♯11)

    static let longest = Array(61...72)                     // all 12 notes, the longest name there is: D♭Δ13(11,♭9,♯9,♯11,♭13,♯13)

    @MainActor private func heights(_ notes: [Int]) -> (box: CGFloat, window: CGFloat) {
        let piano = PianoEngine()
        piano.setVolume(0)
        for n in notes { piano.noteOn(n) }
        piano.noteState.show()
        defer { piano.panic() }
        let box = NSHostingView(rootView: ChordBox(piano: piano, notes: piano.noteState))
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
}
