import Foundation
import Combine

// One key on screen: lit or not. Each key watches only its own light, so a note redraws one key and not all of them.
final class KeyLight: ObservableObject {
    @Published fileprivate(set) var on = false
}

// Which notes are down. Kept apart from the engine so playing notes only redraws the keyboard and chord box,
// never the menus and pickers (which used to rebuild while a menu was open).
// The sound goes first: `active` and `chord` are right at once, the screen follows a moment later (shownPitches, lights).
// Notes that arrive close together (a chord) are drawn together, so no note has to wait for the drawing of the one before.
final class NoteState: ObservableObject {
    static let quiet: TimeInterval = 0.006     // draw when no note came for this long...
    static let longest: TimeInterval = 0.014   // ...but never later than this after the first one
    static let blink: TimeInterval = 0.02      // a tap that is already over still lights its key for one screen refresh

    var active = Set<Int>() {
        didSet {
            if active == oldValue { return }
            tapped.formUnion(active.subtracting(oldValue))
            changed()
        }
    }
    var chord = ChordMemory() { didSet { if chord.pitches != oldValue.pitches { changed() } } }   // notes the chord display names (held + sustained)

    @Published private(set) var shownPitches = Set<Int>()   // what the chord display shows
    let lights = (0..<128).map { _ in KeyLight() }

    private var tapped = Set<Int>()   // pressed since the last drawing
    private var glow: [Int: TimeInterval] = [:]   // taps already over: lit until this time
    private var lit = Set<Int>()
    private var firstChange: TimeInterval?   // since when a drawing is due
    private var lastChange: TimeInterval = 0
    private var timer: Timer?

    private func changed() {
        lastChange = ProcessInfo.processInfo.systemUptime
        if firstChange != nil { return }   // a drawing is already on its way
        firstChange = lastChange
        wait(NoteState.quiet)
    }

    private func wait(_ time: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: time, repeats: false) { [weak self] _ in self?.timerFired() }
        RunLoop.main.add(t, forMode: .common)   // also while a menu is open or a slider is dragged
        timer = t
    }

    private func timerFired() {
        guard let first = firstChange else { show(); return }   // nothing new: only a short tap whose light goes off
        if let more = NoteState.wait(now: ProcessInfo.processInfo.systemUptime, first: first, last: lastChange) { wait(more) } else { show() }
    }

    // How much longer to wait before drawing; nil = draw now.
    static func wait(now: TimeInterval, first: TimeInterval, last: TimeInterval) -> TimeInterval? {
        let more = min(last + quiet, first + longest) - now
        return more > 0.0005 ? more : nil
    }

    // Brings the screen up to date. Only what really changed is drawn.
    func show() {
        firstChange = nil
        timer?.invalidate()
        let now = ProcessInfo.processInfo.systemUptime
        for n in tapped where !active.contains(n) { glow[n] = now + NoteState.blink }
        tapped = []
        glow = glow.filter { $0.value > now + 0.0005 }
        let next = active.union(glow.keys)
        for n in next.symmetricDifference(lit) where lights.indices.contains(n) { lights[n].on = next.contains(n) }
        lit = next
        if shownPitches != chord.pitches { shownPitches = chord.pitches }
        if let end = glow.values.min() { wait(end - now) }   // then the light of the short tap goes off again
    }
}
