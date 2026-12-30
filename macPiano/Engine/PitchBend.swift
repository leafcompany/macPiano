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
    var style: GuitarStyle? = nil                 // nil = the normal curve

    static func shape(_ t: Double) -> Double {
        let u = pow(min(1, max(0, t)), 1.3)       // the start is softer than the end
        return u * u * (3 - 2 * u)
    }
    func value(at now: TimeInterval) -> Double {
        if isDone(at: now) { return to }
        return from + (to - from) * (style?.shape((now - start) / duration) ?? BendCurve.shape((now - start) / duration))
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
    // Without the vibrato of a guitar bend.
    func value(at now: TimeInterval) -> Double {
        let v = curves[home].map { $0.value(at: now) } ?? (hold == nil && drag == nil ? values[home] : aim)
        return min(1, max(-1, v))
    }
    var isGliding: Bool { return curves.contains { $0 != nil } }
    var isMoving: Bool { return isGliding || hold != nil || drag != nil }

    // Guitar bends (all of it unused in a normal bend)
    private(set) var gains = [1.0, 1.0]           // level of each lane
    private var aim = 0.0                         // where the held bend goes
    private var unit = 0.0                        // one cent as a part of the bend range
    private var hold: GuitarHold?
    private var arrived: TimeInterval = 0
    private var fades: [Fade?] = [nil, nil]
    private var levels = [1.0, 1.0]               // like gains, but without the vibrato's small movement
    private var fading = true                     // the sound dies out by itself, so a held bend slowly loses level
    private struct Fade: Equatable {
        let from: Double, start: TimeInterval
        let to: Double                            // without fading: a rest of the last vibrato movement goes away
        func level(_ t: Double, fading: Bool) -> Double {
            fading ? max(0.4, from * pow(10, GuitarHold.fade(t) / 20)) : to + (from - to) * exp(-max(0, t) / 0.15)
        }
    }

    // Another instrument during a held bend: the level goes on from where it is.
    mutating func setFading(_ on: Bool, now: TimeInterval) {
        if on == fading { return }
        for i in 0..<2 {
            guard let f = fades[i] else { continue }
            let level = f.level(drag?.faded ?? (now - f.start), fading: fading)
            fades[i] = Fade(from: level, start: now, to: fading ? level : f.to)
        }
        drag?.faded = 0
        fading = on
    }
    private var drag: Drag?
    // The slider under the mouse: the hand makes the bend, the style adds its vibrato and fade while the hand is still.
    private struct Drag: Equatable {
        let hold: GuitarHold
        let start: TimeInterval
        var last: TimeInterval
        var position: Double                      // follows the mouse 20 ms behind, so its steps can't be heard
        var anchor: Double                        // where the hand was last seen moving, and when
        var still: TimeInterval
        var depth = 0.0                           // of the vibrato; negative in a bend down
        var faded = 0.0                           // seconds of fading so far
    }

    // ringing: which lanes have notes that are held or kept by the pedal
    private mutating func begin(_ ringing: [Bool]) {
        if phase == .holding { return }
        if !ringing[home] && ringing[other] { home = other }
        if !ringing[other] { values[other] = values[home]; curves[other] = nil }
        split = ringing[home]
        fresh = false
        phase = .holding
    }

    // The slider in a guitar style: the pitch goes where the mouse is.
    mutating func drag(to v: Double, ringing: [Bool], now: TimeInterval, guitar: GuitarBend) {
        begin(ringing)
        step(now)
        aim = v
        if var d = drag {
            if abs(v - d.anchor) > 0.02 { d.anchor = v; d.still = now }
            drag = d
            return
        }
        hold = nil
        curves = [nil, nil]
        fading = guitar.fades
        unit = 1 / Double(100 * max(1, guitar.range))
        for i in 0..<2 { fades[i] = ringing[i] ? Fade(from: gains[i], start: now, to: levels[i]) : nil }
        drag = Drag(hold: GuitarHold(style: guitar.style, touch: guitar.touch), start: now, last: now, position: values[home], anchor: v, still: now)
    }

    private mutating func stepDrag(_ now: TimeInterval) {
        guard var d = drag else { return }
        let dt = max(0, now - d.last)
        d.last = now
        d.position += (aim - d.position) * (1 - exp(-dt / 0.02))
        if abs(d.position - aim) < 1e-5 { d.position = aim }
        // Full vibrato from one semitone on, less in a smaller bend.
        let wanted = d.hold.amount(now - d.still) * max(-1, min(1, aim / (100 * unit)))
        d.depth += (wanted - d.depth) * (1 - exp(-dt / 0.05))
        d.faded += dt * min(1, abs(d.depth))
        let t = now - d.start
        let v = d.position + d.hold.vibrato(t, depth: d.depth) * unit
        values = [v, v]
        for i in 0..<2 {
            guard let f = fades[i] else { continue }
            let level = f.level(d.faded, fading: fading)
            levels[i] = fading ? level : f.to
            gains[i] = level * pow(10, d.hold.swell(t, depth: abs(d.depth)) / 20)
        }
        drag = d
        if aim == 0 && d.position == 0 && abs(d.depth) < 0.001 { reset() }   // back in the middle: nothing left to do
    }

    // MIDI wheel, and the slider in a linear bend: every note follows directly.
    mutating func steer(_ v: Double, ringing: [Bool]) {
        if v == 0 { reset(); return }
        begin(ringing)
        hold = nil
        drag = nil
        fades = [nil, nil]
        values = [v, v]
        curves = [nil, nil]
    }

    // speed: how much of the range per second on average (the curve changes the way, not the time)
    mutating func bend(to target: Double, speed: Double, ringing: [Bool], now: TimeInterval, guitar: GuitarBend? = nil) {
        begin(ringing)
        guard let guitar else {
            step(now)
            hold = nil
            drag = nil
            glide(to: target, speed: speed, now: now)
            return
        }
        step(now)
        drag = nil
        let distance = values.map { abs(target - $0) }.max() ?? 0
        let duration = max(0.11, guitar.style.seconds(section: guitar.section) * distance) * guitar.touch.time
        unit = 1 / Double(100 * max(1, guitar.range))
        fading = guitar.fades
        aim = target
        arrived = now + duration
        // Both keys: the middle, a plain pitch.
        hold = target == 0 ? nil : GuitarHold(style: guitar.style, touch: guitar.touch)
        let end = target + (target == 0 ? 0 : (target > 0 ? 1 : -1) * guitar.style.arrival * unit)
        curves = values.map { BendCurve(from: $0, to: end, start: now, duration: duration, style: guitar.style) }
        for i in 0..<2 { fades[i] = target != 0 && ringing[i] ? Fade(from: gains[i], start: now, to: levels[i]) : nil }
    }

    mutating func release(speed: Double, now: TimeInterval, guitar: GuitarBend? = nil) {
        if phase != .holding { return }
        if let guitar {
            step(now)
            let duration = guitar.style.releaseSeconds(section: guitar.section) * guitar.touch.time
            curves = values.map { $0 == 0 ? nil : BendCurve(from: $0, to: 0, start: now, duration: duration, style: guitar.style) }
        } else {
            glide(to: 0, speed: speed, now: now)
        }
        hold = nil
        drag = nil
        fades = [nil, nil]                        // the level stays where it is: a ringing note never gets louder again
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
        stepDrag(now)
        if let hold {
            let t = now - arrived
            if t >= 0 {
                let v = aim + (aim < 0 ? -1 : 1) * hold.cents(t) * unit
                for i in 0..<2 where curves[i] == nil { values[i] = v }
            }
            for i in 0..<2 {
                guard let f = fades[i] else { continue }
                let level = f.level(now - f.start, fading: fading)
                levels[i] = fading ? level : f.to
                gains[i] = level * pow(10, hold.swell(max(0, t)) / 20)
            }
        }
        if phase == .returning && !isMoving { phase = .idle }
    }

    // The lane for a new note.
    mutating func laneForNote(ringing: [Bool], now: TimeInterval = 0) -> Int {
        let lane = pickLane(ringing: ringing)
        if !ringing[lane] {
            levels[lane] = 1
            gains[lane] = 1                       // new notes start at their normal level
            if let h = hold, lane == home {       // the bend came first: its vibrato and fade begin with the note
                arrived = max(arrived, now)
                fades[lane] = Fade(from: 1, start: now, to: 1)
                hold = h
            }
            if drag != nil, lane == home {
                fades[lane] = Fade(from: 1, start: now, to: 1)
                drag?.faded = 0
                drag?.still = now
            }
        }
        return lane
    }

    private mutating func pickLane(ringing: [Bool]) -> Int {
        switch phase {
        case .idle:
            if !ringing[home] && ringing[other] { home = other }
            // After a guitar bend: rather the lane that is still at its normal level.
            if gains[home] < 1 && (!ringing[other] || gains[other] > gains[home]) { home = other }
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

    mutating func reset() {
        let old = self
        self = BendLanes(home: home)
        levels = old.levels
        gains = old.gains                            // a ringing note doesn't get louder; the next note starts at its normal level
    }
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
