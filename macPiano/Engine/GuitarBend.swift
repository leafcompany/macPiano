import Foundation

// Settings > Keyboard > Bend style. The number is saved, never the name, so a name can change here without breaking anything.
enum BendStyle: Int, CaseIterable {
    case automatic, linear, string, natural

    static let key = "s.bendStyle"

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .linear: return "Linear Bend"
        case .string: return "String Bend"
        case .natural: return "Natural Bend"
        }
    }
    var summary: String {
        switch self {
        case .automatic: return "Picks the best bend for each sound."
        case .linear: return "Clean and steady, like a synth."
        case .string: return "Sounds like a guitar bend."
        case .natural: return "Slides like a blues slide guitar."
        }
    }
    // nil = the linear bend, without anything from this file.
    func guitar(isGuitar: Bool) -> GuitarStyle? {
        switch self {
        case .automatic: return isGuitar ? .rock : nil
        case .linear: return nil
        case .string: return .rock
        case .natural: return .slide
        }
    }

    // Apple GM: General MIDI programs 25 to 32 (index 24...31, bank 0x79); in any soundfont a name with "guitar" in it.
    // Basses are not guitars here. Guitar Fret Noise is a sound effect.
    static func isGuitar(name: String, program: Int, msb: Int, builtIn: Bool) -> Bool {
        if builtIn && msb == 0x79 { return (24...31).contains(program) }
        return name.range(of: "guitar", options: .caseInsensitive) != nil && name.range(of: "fret noise", options: .caseInsensitive) == nil
    }
}

// The two bends that sound like a string: instead of one smooth glide to a pitch that then stands still, the bend eases in,
// settles, gets a vibrato and slowly loses level. All numbers were chosen by measuring rendered notes.
// rock = String Bend, slide = Natural Bend.
enum GuitarStyle: Int, CaseIterable {
    case rock, slide

    // The way of a bend: 0...1 for time and distance.
    func shape(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        switch self {
        case .rock: return 1 - pow(1 - pow(t, 1.5), 2.4)          // gentle push, fast middle, long arrival
        case .slide: let u = pow(t, 1.1); return u * u * (3 - 2 * u)
        }
    }
    // Seconds for a full bend at each of the eight bend speeds: never as fast as a snap.
    func seconds(section: Int) -> Double {
        let rock = [0.42, 0.34, 0.28, 0.23, 0.19, 0.16, 0.14, 0.12][min(7, max(0, section))]
        return self == .rock ? rock : rock * 1.4
    }
    func releaseSeconds(section: Int) -> Double { min(0.25, max(0.12, seconds(section: section) * 0.8)) }

    // Cents, positive = farther than the target. A rock bend arrives a little short, a slide goes a little past it.
    var arrival: Double { self == .rock ? -6 : 15 }
    var settling: Double { self == .rock ? 0.2 : 0.25 }
    // Vibrato: rock lets the bent string go back a little and pushes it again (only below the target), a slide swings around it.
    var vibratoDelay: Double { self == .rock ? 0.22 : 0.1 }
    var vibratoGrowth: Double { self == .rock ? 0.4 : 0.45 }
    var vibratoRate: Double { self == .rock ? 5.5 : 4.7 }
}

// What makes one bend a little different from the next.
struct BendTouch: Equatable {
    var time = 1.0        // 0.9...1.1 times the duration
    var rate = 0.0        // where the slow drift of the vibrato's rate and depth starts, 0...1
    var depth = 0.0
    static func random() -> BendTouch { BendTouch(time: .random(in: 0.9...1.1), rate: .random(in: 0...1), depth: .random(in: 0...1)) }
}

// The part of a guitar bend after the glide, while the key is held. t = seconds since the arrival.
struct GuitarHold: Equatable {
    let style: GuitarStyle
    let touch: BendTouch

    private static func ease(_ t: Double) -> Double { let u = min(1, max(0, t)); return u * u * (3 - 2 * u) }

    func settle(_ t: Double) -> Double { style.arrival * (1 - GuitarHold.ease(t / style.settling)) }

    func amount(_ t: Double) -> Double {
        GuitarHold.ease((t - style.vibratoDelay) / style.vibratoGrowth) * (1 + 0.12 * sin(2 * .pi * (0.53 * t + touch.depth)))
    }
    // The rate drifts by 4%; the phase is its integral, so it never jumps.
    private func phase(_ t: Double) -> Double {
        let v = max(0, t - style.vibratoDelay), slow = 2 * Double.pi * 0.37, start = 2 * Double.pi * touch.rate
        return 2 * .pi * style.vibratoRate * (v + 0.04 / slow * (cos(start) - cos(slow * v + start)))
    }
    // depth: nil = as it grows by itself (keys); the mouse has its own.
    func vibrato(_ t: Double, depth: Double? = nil) -> Double {
        let depth = depth ?? amount(t)
        switch style {
        case .rock: return -19 * depth * (1 - cos(phase(t)))
        case .slide: return 25 * depth * sin(phase(t))
        }
    }
    func cents(_ t: Double) -> Double { settle(t) + vibrato(t) }
    // The small change of level that goes with the vibrato, in decibels.
    func swell(_ t: Double, depth: Double? = nil) -> Double { 0.35 * (depth ?? amount(t)) * (style == .rock ? (cos(phase(t)) - 1) : sin(phase(t))) }

    // How a held note fades, in decibels: a string does, the looped samples of a soundfont often don't.
    static func fade(_ t: Double) -> Double { -5 * (1 - exp(-max(0, t) / 1.6)) }
}

// Everything a guitar bend needs from the outside.
struct GuitarBend: Equatable {
    let style: GuitarStyle
    let section: Int       // bend speed
    let range: Int         // semitones
    let touch: BendTouch
}
