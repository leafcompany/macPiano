import XCTest
@testable import macPiano

final class GuitarBendTests: XCTestCase {
    private func guitar(_ style: GuitarStyle, section: Int = 3, touch: BendTouch = BendTouch()) -> GuitarBend {
        GuitarBend(style: style, section: section, range: 2, touch: touch)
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

    func testStyleIsSaved() {
        let d = MemoryDefaults()
        let f = ExperimentalFlags(defaults: d)
        XCTAssertFalse(f.isOn(.guitarBends))
        XCTAssertEqual(f.guitarStyle, .rock)
        f.guitarStyle = .slide
        f.set(.guitarBends, true)
        XCTAssertEqual(ExperimentalFlags(defaults: d).guitarStyle, .slide)
        XCTAssertTrue(ExperimentalFlags(defaults: d).isOn(.guitarBends))
    }

    // The whole engine: on = vibrato while the key is held, everything stops at the release, off = the normal bend.
    @MainActor func testEngine() {
        let flags = ExperimentalFlags.shared, u = UserDefaults.standard
        let old = u.object(forKey: ExperimentalFlag.guitarBends.key) as? Bool
        defer {
            flags.set(.guitarBends, old ?? false)
            if old == nil { u.removeObject(forKey: ExperimentalFlag.guitarBends.key) }
        }
        func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
        flags.set(.guitarBends, false)
        let piano = PianoEngine()
        flags.set(.guitarBends, true)
        wait(0.1)
        piano.handleKeyDown(KeyMap.bendUp)
        wait(1.6)
        var seen: [Double] = []
        for _ in 0..<20 { wait(0.02); seen.append(piano.lanes.value) }
        XCTAssertGreaterThan((seen.max() ?? 0) - (seen.min() ?? 0), 0.05)
        XCTAssertEqual(piano.bend.value, 1)
        piano.releaseComputerKeys()
        wait(0.6)
        XCTAssertEqual(piano.lanes.values, [0, 0])
        XCTAssertFalse(piano.lanes.isMoving)
        XCTAssertEqual(piano.bend.value, 0)
        flags.set(.guitarBends, false)
        wait(0.1)
        piano.handleKeyDown(KeyMap.bendUp)
        wait(0.8)
        XCTAssertEqual(piano.lanes.value, 1)
        XCTAssertFalse(piano.lanes.isMoving)
        piano.releaseComputerKeys()
        wait(0.3)
    }
}
