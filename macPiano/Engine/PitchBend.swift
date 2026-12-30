import Foundation

// The eight bend speeds in Settings. The first seven are each about 1.3 times as fast as the one before, so every step sounds
// like the same change: a full bend takes 417, 317, 241, 183, 139, 106 or 81 ms. The last one is almost instant (20 ms).
enum BendSpeed {
    static let sections = (0...6).map { 0.04 * pow(0.207 / 0.04, Double($0) / 6) } + [1 / (60 * 0.02)]
    static let standard = sections[4]

    static func section(_ speed: Double) -> Int {
        let v = log(max(speed, 0.001))
        return sections.indices.min { abs(log(sections[$0]) - v) < abs(log(sections[$1]) - v) } ?? 4
    }
    static func nearest(_ speed: Double) -> Double { sections[section(speed)] }
}

// One glide of the pitch: soft start, faster in the middle, slows down before it arrives (the owner's curve). It ends exactly
// on the target and never goes past it.
struct BendCurve: Equatable {
    let from: Double
    let to: Double
    let start: TimeInterval
    let duration: TimeInterval

    static func shape(_ t: Double) -> Double {
        let u = pow(min(1, max(0, t)), 1.3)       // the start is softer than the end
        return u * u * (3 - 2 * u)
    }
    func value(at now: TimeInterval) -> Double {
        if isDone(at: now) { return to }
        return from + (to - from) * BendCurve.shape((now - start) / duration)
    }
    func isDone(at now: TimeInterval) -> Bool { duration <= 0 || now >= start + duration }
}

// Which notes a bend moves. Apple's sampler bends all of its notes together, so there are two with the same sound (lanes).
// Notes that sound when a bend begins stay in the home lane and glide back with it. Notes started later in that bend go to the
// other lane: bent while the bend is held, and in tune at once when it is let go. If nothing sounded when the bend began,
// the first notes are the bent ones and glide back too.
struct BendLanes: Equatable {
    private enum Phase { case idle, holding, returning }
    private(set) var values = [0.0, 0.0]          // -1...1 for each lane
    private var curves: [BendCurve?] = [nil, nil]
    private var phase = Phase.idle
    private var home = 0
    private var split = false                     // notes of this bend go to the other lane
    private var fresh = false                     // the other lane has notes of this bend
    private var other: Int { return 1 - home }

    var value: Double { return values[home] }     // the bend you see
    // The same at any moment, for the slider: it is drawn when the display refreshes, not when the sound gets its next step.
    func value(at now: TimeInterval) -> Double { return curves[home]?.value(at: now) ?? values[home] }
    var isMoving: Bool { return curves.contains { $0 != nil } }

    // ringing: which lanes have notes that are held or kept by the pedal
    private mutating func begin(_ ringing: [Bool]) {
        if phase == .holding { return }
        if !ringing[home] && ringing[other] { home = other }
        if !ringing[other] { values[other] = values[home]; curves[other] = nil }
        split = ringing[home]
        fresh = false
        phase = .holding
    }

    // Slider and MIDI wheel: every note follows directly.
    mutating func steer(_ v: Double, ringing: [Bool]) {
        if v == 0 { reset(); return }
        begin(ringing)
        values = [v, v]
        curves = [nil, nil]
    }

    // speed: how much of the range per second on average (the curve changes the way, not the time)
    mutating func bend(to target: Double, speed: Double, ringing: [Bool], now: TimeInterval) {
        begin(ringing)
        glide(to: target, speed: speed, now: now)
    }

    mutating func release(speed: Double, now: TimeInterval) {
        if phase != .holding { return }
        glide(to: 0, speed: speed, now: now)
        phase = .returning                        // only now: before the glide nothing moves, which would count as finished
        if fresh { values[other] = 0; curves[other] = nil }
        step(now)
    }

    private mutating func glide(to target: Double, speed: Double, now: TimeInterval) {
        step(now)
        let duration = (values.map { abs(target - $0) }.max() ?? 0) / max(speed, 0.01)
        curves = values.map { $0 == target ? nil : BendCurve(from: $0, to: target, start: now, duration: duration) }
    }

    mutating func step(_ now: TimeInterval) {
        for i in 0..<2 {
            guard let c = curves[i] else { continue }
            values[i] = c.value(at: now)
            if c.isDone(at: now) { curves[i] = nil }
        }
        if phase == .returning && !isMoving { phase = .idle }
    }

    // The lane for a new note.
    mutating func laneForNote(ringing: [Bool]) -> Int {
        switch phase {
        case .idle:
            if !ringing[home] && ringing[other] { home = other }
            return home
        case .holding:
            if !split { return home }
            fresh = true
            return other
        case .returning:
            if !fresh { values[other] = 0; curves[other] = nil; fresh = true }
            return other
        }
    }

    mutating func reset() { self = BendLanes(home: home) }
    init() {}
    private init(home: Int) { self.home = home }
}

// How the slider moves. Only for the eye: it follows the bend like on a spring, so it goes a little past the middle and
// settles, and at an end the rest of the swing becomes a squish. The sound never uses it.
struct BendMotion: Equatable {
    private(set) var position = 0.0
    private(set) var velocity = 0.0
    private static let stiffness = 35.0           // radians per second
    private static let damping = 0.6

    var slider: Double { return min(1, max(-1, position)) }
    // -1...1: how hard the thumb pushes against the left or right end
    var squish: Double { return min(1, max(-1, (position - slider) / 0.07)) }

    mutating func jump(to v: Double) { position = v; velocity = 0 }

    // Returns true when it has settled on the target.
    mutating func step(toward target: Double, seconds: Double) -> Bool {
        var left = min(0.1, max(0, seconds))
        while left > 0 {
            let dt = min(left, 0.002)
            let pull = BendMotion.stiffness * BendMotion.stiffness * (target - position)
            velocity += (pull - 2 * BendMotion.damping * BendMotion.stiffness * velocity) * dt
            position += velocity * dt
            left -= dt
        }
        if abs(position - target) > 0.002 || abs(velocity) > 0.05 { return false }
        jump(to: target)
        return true
    }
}
