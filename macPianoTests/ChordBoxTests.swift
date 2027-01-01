import XCTest
import SwiftUI
@testable import macPiano

// A long chord name is drawn smaller to fit; the box (and with it the window's minimum height) must not change.
final class ChordBoxTests: XCTestCase {
    static let long = [60, 61, 62, 63, 64, 65, 66, 67]     // C to G chromatic: C(9,11,♭9,♯9,♯11)

    static let longest = Array(61...72)                     // all 12 notes, the longest name there is: D♭Δ13(11,♭9,♯9,♯11,♭13,♯13)

    @MainActor private func heights(_ notes: [Int], width: CGFloat = WindowSize.minWidth) -> (box: CGFloat, window: CGFloat) {
        let piano = PianoEngine()
        piano.setVolume(0)
        for n in notes { piano.noteOn(n) }
        piano.noteState.show()
        defer { piano.panic() }
        let box = NSHostingView(rootView: ChordBox(piano: piano, notes: piano.noteState))
        let window = NSHostingView(rootView: ContentView(piano: piano).frame(width: width))
        return (box.fittingSize.height, window.fittingSize.height)
    }

    @MainActor func testHeightIsTheSameForEveryChordName() {
        for width in [WindowSize.smallestWidth, WindowSize.minWidth, WindowSize.defaultWidth] {
            let empty = heights([], width: width)
            XCTAssertEqual(empty.window, WindowSize.height, accuracy: 0.01, "\(width)")
            for notes in [[60, 64, 67], [60, 64, 67, 71], ChordBoxTests.long, ChordBoxTests.longest, Array(60...71)] {
                let h = heights(notes, width: width)
                XCTAssertEqual(h.box, empty.box, accuracy: 0.01, "\(notes) \(width)")
                XCTAssertEqual(h.window, empty.window, accuracy: 0.01, "\(notes) \(width)")
            }
        }
    }

    // The color a view has at a point (from its top left), drawn on a clear background.
    @MainActor private func color(_ view: some View, _ name: NSAppearance.Name, at point: (NSSize) -> NSPoint) -> [Int] {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: name)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return [] }
        host.cacheDisplay(in: host.bounds, to: rep)
        let p = point(host.bounds.size), scale = CGFloat(rep.pixelsWide) / host.bounds.width
        var pixel = [Int](repeating: 0, count: 5)
        rep.getPixel(&pixel, atX: Int(p.x * scale), y: Int(p.y * scale))
        return Array(pixel.prefix(4))
    }

    @MainActor func testChordBoxAndSwitchTraysHaveTheGrayOfTheButtons() throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Native buttons look different before macOS 26.") }
        let piano = PianoEngine()
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let button = color(Button { } label: { Text(" ").frame(width: 60) }.buttonStyle(.bordered), name) { NSPoint(x: 12, y: $0.height / 2) }
            XCTAssertGreaterThan(button.last ?? 0, 0)
            XCTAssertEqual(color(ChordBox(piano: piano, notes: piano.noteState), name) { NSPoint(x: 12, y: $0.height / 2) }, button)
            // The right end of the tray, beside the padlock.
            let tray = color(LockSwitch(title: "Test", buttonLabel: "", lockLabel: "", locked: false, onSetLocked: { _ in }), name) { NSPoint(x: $0.width - 3, y: $0.height / 2) }
            XCTAssertEqual(tray, button)
        }
    }
}
