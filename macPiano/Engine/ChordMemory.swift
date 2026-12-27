import Foundation

// Which notes count for the chord display: the keys held now plus the notes released while the sustain pedal is down
// (they are still ringing). Holds SOUNDING pitches (transpose included), so changing the octave or Transpose later does
// not rename what is ringing. Every note source and every pedal source goes through PianoEngine.noteOn / noteOff / pedal.
struct ChordMemory: Equatable {
    // Sustain left on with the switch never "lifts the pedal", so notes would pile up into nonsense chords. While it is
    // locked, a pause this long with no key held ends the phrase: the next note starts a new chord.
    static let lockedPause: TimeInterval = 1.0

    private(set) var held: [Int: Int] = [:]        // key note -> sounding pitch
    private(set) var ringing: Set<Int> = []        // sounding pitches released with the pedal down
    private var lastRelease: TimeInterval = 0

    var pitches: Set<Int> { return ringing.union(held.values) }

    mutating func noteOn(_ key: Int, pitch: Int, pedalDown: Bool, locked: Bool, now: TimeInterval) {
        if locked && held.isEmpty && now - lastRelease >= ChordMemory.lockedPause { ringing.removeAll() }
        if let old = held[key], old != pitch, pedalDown { ringing.insert(old) }
        held[key] = pitch
    }

    mutating func noteOff(_ key: Int, pedalDown: Bool, now: TimeInterval) {
        guard let pitch = held.removeValue(forKey: key) else { return }
        if pedalDown { ringing.insert(pitch) }
        lastRelease = now
    }

    mutating func pedalUp() { ringing.removeAll() }
    mutating func clear() { self = ChordMemory() }
}
