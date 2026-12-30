import XCTest
@testable import macPiano

final class GuitarBendTests: XCTestCase {
    private func guitar(_ style: GuitarStyle, section: Int = 3, touch: BendTouch = BendTouch(), fades: Bool = true) -> GuitarBend {
        GuitarBend(style: style, section: section, range: 2, touch: touch, fades: fades)
    }
    // Cents of the home lane after a bend up from a ringing note at 0, sampled 240 times a second.
    private func run(_ g: GuitarBend, seconds: Double) -> (lanes: BendLanes, cents: [Double]) {
        var l = BendLanes(), out: [Double] = []
        l.bend(to: 1, speed: 1, ringing: [true, false], now: 0, guitar: g)
        for i in 0...Int(seconds * 240) { l.step(Double(i) / 240); out.append(l.value * 200) }
        return (l, out)
    }

    func testShapesAreSmoothAndNeverSnap() {
        for style in GuitarStyle.allCases {
            XCTAssertEqual(style.shape(0), 0, accuracy: 1e-9)
            XCTAssertEqual(style.shape(1), 1, accuracy: 1e-9)
            for i in 1...100 { XCTAssertGreaterThanOrEqual(style.shape(Double(i) / 100), style.shape(Double(i - 1) / 100)) }
            let times = (0...7).map { style.seconds(section: $0) }
            XCTAssertEqual(times, times.sorted(by: >))
            XCTAssertGreaterThanOrEqual(times[7], 0.12)
            for s in 0...7 { XCTAssertTrue((0.12...0.25).contains(style.releaseSeconds(section: s))) }
        }
    }

    // Rock: only a little below the pitch. Slide: around it. No jumps, for any touch.
    func testVibratoOfEachStyle() throws {
        for style in GuitarStyle.allCases {
            for (rate, depth) in [(0.0, 0.0), (0.3, 0.7), (0.8, 0.2)] {
                let r = run(guitar(style, touch: BendTouch(time: 1.1, rate: rate, depth: depth)), seconds: 4)
                for i in 1..<r.cents.count { XCTAssertLessThan(abs(r.cents[i] - r.cents[i - 1]), 8) }
                let held = r.cents.suffix(480)
                let low = try XCTUnwrap(held.min()), high = try XCTUnwrap(held.max())
                switch style {
                case .rock:
                    XCTAssertEqual(high, 200, accuracy: 1)
                    XCTAssertTrue((155...170).contains(low), "\(low)")
                case .slide:
                    XCTAssertTrue((218...230).contains(high), "\(high)")
                    XCTAssertTrue((170...182).contains(low), "\(low)")
                }
                XCTAssertTrue(r.lanes.isMoving)
                XCTAssertFalse(r.lanes.isGliding)
                XCTAssertEqual(r.lanes.value(at: 4), 1)            // the slider stands still
            }
        }
    }

    func testVibratoStartsLater() {
        let hold = GuitarHold(style: .rock, touch: BendTouch())
        XCTAssertEqual(hold.vibrato(0.2), 0)
        XCTAssertEqual(hold.settle(0), -6)
        XCTAssertEqual(hold.settle(0.3), 0)
        XCTAssertEqual(GuitarHold(style: .slide, touch: BendTouch()).settle(0), 15)
    }

    // The held note fades and stays at that level after the release; the next note is in tune and at its normal level.
    func testNoteAfterTheRelease() {
        var l = run(guitar(.rock), seconds: 3).lanes
        let level = l.gains[0]
        XCTAssertTrue((0.55...0.7).contains(level), "\(level)")
        l.release(speed: 1, now: 3, guitar: guitar(.rock))
        l.step(3.05)
        XCTAssertGreaterThan(l.value, 0.1)
        XCTAssertEqual(l.laneForNote(ringing: [true, false], now: 3.05), 1)
        XCTAssertEqual(l.values[1], 0)
        XCTAssertEqual(l.gains[1], 1)
        XCTAssertEqual(l.gains[0], level, accuracy: 0.03)
        l.step(3.4)
        XCTAssertEqual(l.values, [0, 0])
        XCTAssertFalse(l.isMoving)
        // Released and quiet: the next note takes the lane at its normal level, also while the old one still rings.
        var ringing = run(guitar(.rock), seconds: 3).lanes
        ringing.release(speed: 1, now: 3, guitar: guitar(.rock))
        ringing.step(4)
        let lane = ringing.laneForNote(ringing: [true, false], now: 4)
        XCTAssertEqual(ringing.gains[lane], 1)
        XCTAssertEqual(lane, 1)
    }

    func testPreBendFallsIntoTheNote() {
        var l = BendLanes()
        l.bend(to: 1, speed: 1, ringing: [false, false], now: 0, guitar: guitar(.slide))
        l.step(2)
        let lane = l.laneForNote(ringing: [false, false], now: 2)
        l.step(2.001)
        XCTAssertEqual(l.values[lane], 1.075, accuracy: 0.002)     // vibrato and fade begin with the note
        XCTAssertEqual(l.gains[lane], 1, accuracy: 0.01)
        l.release(speed: 1, now: 2.3, guitar: guitar(.slide))
        l.step(2.4)
        XCTAssertGreaterThan(l.values[lane], 0.1)
        l.step(2.6)
        XCTAssertEqual(l.values[lane], 0)
    }

    func testBothKeysAreAPlainMiddle() {
        var l = run(guitar(.rock), seconds: 1).lanes
        l.bend(to: 0, speed: 1, ringing: [true, false], now: 1, guitar: guitar(.rock))
        l.step(2)
        XCTAssertEqual(l.value, 0)
        XCTAssertFalse(l.isMoving)
        l.bend(to: -1, speed: 1, ringing: [true, false], now: 2, guitar: guitar(.rock))
        l.step(5)
        XCTAssertTrue((-1.001 ... -0.75).contains(l.value))        // the vibrato goes toward the middle here too
    }

    func testNormalBendHasNoneOfIt() {
        var l = BendLanes()
        l.bend(to: 1, speed: 5, ringing: [true, false], now: 0)
        for i in 1...480 { l.step(Double(i) / 240) }
        XCTAssertEqual(l.value, 1)
        XCTAssertEqual(l.gains, [1, 1])
        XCTAssertFalse(l.isMoving)
    }

    func testStyleForEachSound() {
        XCTAssertEqual(BendStyle.allCases.map(\.rawValue), [0, 1, 2, 3])          // saved numbers: never change them
        XCTAssertEqual(BendStyle.allCases.map(\.title), ["Automatic", "Linear Bend", "String Bend", "Natural Bend"])
        for automatic in [GuitarStyle.rock, .slide, nil] {
            XCTAssertEqual(BendStyle.automatic.guitar(automatic: automatic), automatic)
            XCTAssertNil(BendStyle.linear.guitar(automatic: automatic))
            XCTAssertEqual(BendStyle.string.guitar(automatic: automatic), .rock)
            XCTAssertEqual(BendStyle.natural.guitar(automatic: automatic), .slide)
        }
    }

    // Another instrument, so another style, while a bend is held: letting go starts from the pitch of that moment.
    func testStyleChangesDuringABend() {
        for (before, after) in [(GuitarStyle.rock, nil), (.slide, .rock), (nil, .slide)] as [(GuitarStyle?, GuitarStyle?)] {
            var l = BendLanes()
            l.bend(to: 1, speed: 5, ringing: [true, false], now: 0, guitar: before.map { guitar($0) })
            for i in 0...480 { l.step(Double(i) / 240) }
            let held = l.value
            l.release(speed: 5, now: 2, guitar: after.map { guitar($0) })
            XCTAssertEqual(l.value, held, accuracy: 0.02)
            l.step(3)
            XCTAssertEqual(l.values, [0, 0])
        }
    }

    // The mouse: the pitch follows the hand, the vibrato and the fade only come while it is still, nothing jumps.
    func testMouseDrag() throws {
        for (style, side) in [(GuitarStyle.rock, 1.0), (.slide, 1.0), (.rock, -1.0)] {
            var l = BendLanes(), cents: [Double] = [], gains: [Double] = []
            func run(_ from: Double, _ to: Double, _ hand: ((Double) -> Double)?) {
                for i in Int(from * 240)..<Int(to * 240) {
                    let t = Double(i) / 240
                    if let hand, i % 4 == 0 { l.drag(to: side * hand((t - from) / (to - from)), ringing: [true, false], now: t, guitar: guitar(style)) }
                    l.step(t)
                    cents.append(side * l.value * 200)
                    gains.append(l.gains[0])
                }
            }
            run(0, 0.5) { $0 }
            XCTAssertEqual(try XCTUnwrap(cents.last), 192, accuracy: 6)            // 20 ms behind the hand, no vibrato yet
            XCTAssertEqual(try XCTUnwrap(gains.last), 1, accuracy: 0.02)
            run(0.5, 2.5, nil)
            let still = cents.suffix(240)
            XCTAssertGreaterThan(try XCTUnwrap(still.max()) - XCTUnwrap(still.min()), 30)
            XCTAssertLessThan(l.gains[0], 0.85)
            XCTAssertEqual(l.value(at: 2.5), side * 29 / 30, accuracy: 0.001)       // the thumb stays with the hand
            run(2.5, 3.5) { 1 - 0.5 * $0 }
            let moving = cents.suffix(24)
            for i in 1..<moving.count { XCTAssertLessThanOrEqual(Array(moving)[i], Array(moving)[i - 1] + 0.3) }
            run(3.5, 4.5, nil)
            XCTAssertTrue(l.isMoving)
            // From the mouse to a key and back.
            l.bend(to: side, speed: 1, ringing: [true, false], now: 4.5, guitar: guitar(style))
            run(4.5, 5.5, nil)
            run(5.5, 6) { 1 - 0.7 * $0 }
            l.release(speed: 1, now: 6, guitar: guitar(style))
            run(6, 6.5, nil)
            XCTAssertEqual(l.values, [0, 0])
            XCTAssertFalse(l.isMoving)
            for i in 1..<cents.count { XCTAssertLessThan(abs(cents[i] - cents[i - 1]), 9, "\(style) \(i)") }
            for i in 1..<gains.count { XCTAssertLessThan(abs(gains[i] - gains[i - 1]), 0.01, "\(style) \(i)") }
        }
    }

    func testMouseBackInTheMiddleIsDone() {
        var l = BendLanes()
        l.drag(to: 0.5, ringing: [true, false], now: 0, guitar: guitar(.slide))
        for i in 1...240 { l.step(Double(i) / 240) }
        l.drag(to: 0, ringing: [true, false], now: 1, guitar: guitar(.slide))
        for i in 241...600 { l.step(Double(i) / 240) }
        XCTAssertEqual(l.values, [0, 0])
        XCTAssertFalse(l.isMoving)
    }

    // Sounds that can hold a note keep their level, with keys and mouse, also after many bends; only the vibrato moves it.
    func testNoFadeForHeldSounds() {
        for style in GuitarStyle.allCases {
            for mouse in [false, true] {
                var l = BendLanes(), gains: [Double] = []
                for i in 0..<(240 * 24) {
                    let t = Double(i) / 240, g = guitar(style, fades: false)
                    if i % 720 == 0 { if mouse { l.drag(to: 1, ringing: [true, false], now: t, guitar: g) } else { l.bend(to: 1, speed: 1, ringing: [true, false], now: t, guitar: g) } }
                    if i % 720 == 600 { l.release(speed: 1, now: t, guitar: g) }
                    l.step(t)
                    gains.append(l.gains[0])
                }
                for g in gains { XCTAssertTrue((0.89...1.06).contains(g), "\(style) \(mouse) \(g)") }
                // It never adds up: the eighth bend is as loud as the first.
                func mean(_ bend: Int) -> Double { gains[(bend * 720 + 240)..<(bend * 720 + 600)].reduce(0, +) / 360 }
                XCTAssertEqual(mean(7), mean(0), accuracy: 0.01)
                for i in 1..<gains.count { XCTAssertLessThan(abs(gains[i] - gains[i - 1]), 0.01) }
            }
        }
    }

    // Another instrument during a held bend: no jump, the fade stops or starts from there.
    func testFadeChangesDuringABend() {
        for mouse in [false, true] {
            for before in [true, false] {
                var l = BendLanes(), gains: [Double] = []
                let g = guitar(.rock, fades: before)
                if mouse { l.drag(to: 1, ringing: [true, false], now: 0, guitar: g) } else { l.bend(to: 1, speed: 1, ringing: [true, false], now: 0, guitar: g) }
                for i in 0..<1200 {
                    if i == 480 { l.setFading(!before, now: Double(i) / 240) }
                    l.step(Double(i) / 240)
                    gains.append(l.gains[0])
                }
                for i in 1..<gains.count { XCTAssertLessThan(abs(gains[i] - gains[i - 1]), 0.01) }
                let middle = gains[430..<480].max() ?? 0, end = gains.suffix(50).max() ?? 0
                if before { XCTAssertEqual(end, middle, accuracy: 0.05); XCTAssertLessThan(end, 0.85) }
                else { XCTAssertGreaterThan(middle, 0.95); XCTAssertLessThan(end, 0.8) }
            }
        }
    }

    // By hand or Automatic: the instrument alone decides about the fade.
    @MainActor func testFadeInTheEngine() throws {
        let u = UserDefaults.standard, old = u.object(forKey: BendStyle.key)
        defer { if let old { u.set(old, forKey: BendStyle.key) } else { u.removeObject(forKey: BendStyle.key) } }
        let piano = PianoEngine()
        piano.presets = PianoEngine.appleGMPresets
        for (program, fades) in [(25, true), (0, true), (65, false), (40, false), (52, false), (73, false), (19, false)] {
            piano.presetIndex = try XCTUnwrap(piano.presets.firstIndex { $0.msb == 0x79 && $0.program == program })
            for style in BendStyle.allCases {
                piano.settings.bendStyle = style
                XCTAssertEqual(piano.bendFades, fades, "\(program) \(style)")
            }
        }
    }

    func testStyleIsSaved() {
        let u = UserDefaults.standard, old = u.object(forKey: BendStyle.key)
        defer { if let old { u.set(old, forKey: BendStyle.key) } else { u.removeObject(forKey: BendStyle.key) } }
        u.removeObject(forKey: BendStyle.key)
        XCTAssertEqual(AppSettings().bendStyle, .automatic)
        AppSettings().bendStyle = .natural
        XCTAssertEqual(AppSettings().bendStyle, .natural)
        XCTAssertEqual(u.integer(forKey: BendStyle.key), 3)
        u.set(99, forKey: BendStyle.key)
        XCTAssertEqual(AppSettings().bendStyle, .automatic)
    }

    // The whole engine, keys and mouse: a style brings vibrato and everything stops at the release; linear stays linear.
    @MainActor func testEngine() {
        let u = UserDefaults.standard, old = u.object(forKey: BendStyle.key)
        defer { if let old { u.set(old, forKey: BendStyle.key) } else { u.removeObject(forKey: BendStyle.key) } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
        let piano = PianoEngine()
        let bends: [(start: () -> Void, end: () -> Void)] = [
            ({ piano.handleKeyDown(KeyMap.bendUp) }, { piano.releaseComputerKeys() }),
            ({ piano.setBend(0.5); piano.setBend(1) }, { piano.setBendTarget(0) }),
        ]
        for style in [BendStyle.string, .natural, .linear] {
            piano.settings.bendStyle = style
            for b in bends {
                b.start()
                wait(1.2)
                var seen: [Double] = []
                for _ in 0..<20 { wait(0.02); seen.append(piano.lanes.value) }
                let width = (seen.max() ?? 0) - (seen.min() ?? 0)
                if style == .linear {
                    XCTAssertEqual(width, 0)
                    XCTAssertFalse(piano.lanes.isMoving)
                } else {
                    XCTAssertGreaterThan(width, 0.05)
                }
                XCTAssertEqual(piano.bend.value, 1)
                b.end()
                wait(0.6)
                XCTAssertEqual(piano.lanes.values, [0, 0])
                XCTAssertFalse(piano.lanes.isMoving)
                XCTAssertEqual(piano.bend.value, 0)
            }
        }
    }
}
