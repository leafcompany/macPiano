import XCTest
@testable import macPiano

final class PitchBendTests: XCTestCase {
    func testCurveIsSoftAtBothEndsAndExact() {
        let c = BendCurve(from: 0, to: 1, start: 10, duration: 1)
        XCTAssertEqual(c.value(at: 10), 0)
        XCTAssertEqual(c.value(at: 11), 1)
        XCTAssertEqual(c.value(at: 99), 1)
        XCTAssertLessThan(c.value(at: 10.1), 0.03)
        XCTAssertGreaterThan(c.value(at: 10.9), 0.95)
        var last = 0.0
        for i in 0...1000 {
            let v = c.value(at: 10 + Double(i) / 1000)
            XCTAssertGreaterThanOrEqual(v, last)
            XCTAssertLessThanOrEqual(v, 1)
            last = v
        }
    }

    func testSameTimeAsBefore() {
        var l = BendLanes()
        l.bend(to: 1, speed: 60 * 0.12, ringing: [true, false], now: 0)
        l.step(1 / (60 * 0.12) - 0.001)
        XCTAssertLessThan(l.value, 1)
        l.step(1 / (60 * 0.12) + 0.001)
        XCTAssertEqual(l.value, 1)
        XCTAssertFalse(l.isMoving)
    }

    // D, bend up to E, let go, G: D glides back, G is in tune from the start.
    func testNoteAfterTheReleaseIsInTune() {
        var l = BendLanes()
        XCTAssertEqual(l.laneForNote(ringing: [false, false]), 0)
        l.bend(to: 1, speed: 7, ringing: [true, false], now: 0)
        l.step(1)
        XCTAssertEqual(l.value, 1)
        l.release(speed: 20, now: 1)
        l.step(1.02)
        XCTAssertEqual(l.laneForNote(ringing: [true, false]), 1)
        XCTAssertEqual(l.values[1], 0)
        XCTAssertGreaterThan(l.values[0], 0)
        l.step(2)
        XCTAssertEqual(l.values, [0, 0])
    }

    // G already pressed while the bend is held: bent until the release, then in tune at once.
    func testNoteDuringTheBendIsInTuneAtTheRelease() {
        var l = BendLanes()
        l.bend(to: 1, speed: 7, ringing: [true, false], now: 0)
        l.step(1)
        XCTAssertEqual(l.laneForNote(ringing: [true, false]), 1)
        XCTAssertEqual(l.values[1], 1)
        l.release(speed: 20, now: 1)
        XCTAssertEqual(l.values[1], 0)
        XCTAssertEqual(l.values[0], 1)
    }

    // Bend first, then the note: that note is the bent one and glides back.
    func testBendBeforeTheNote() {
        var l = BendLanes()
        l.bend(to: -1, speed: 7, ringing: [false, false], now: 0)
        l.step(1)
        XCTAssertEqual(l.laneForNote(ringing: [false, false]), 0)
        XCTAssertEqual(l.laneForNote(ringing: [true, false]), 0)
        l.release(speed: 20, now: 1)
        XCTAssertEqual(l.values, [-1, -1])
    }

    // A new bend before the last one is back: every note joins it from where it is, without a jump.
    func testBendAgainAndTheOtherWay() {
        var l = BendLanes()
        l.bend(to: 1, speed: 7, ringing: [true, false], now: 0)
        l.step(1)
        l.release(speed: 20, now: 1)
        l.step(1.025)
        XCTAssertEqual(l.laneForNote(ringing: [true, false]), 1)
        let before = l.values
        l.bend(to: -1, speed: 7, ringing: [true, true], now: 1.025)
        XCTAssertEqual(l.values, before)
        l.step(3)
        XCTAssertEqual(l.values, [-1, -1])
        l.release(speed: 20, now: 3)
        l.step(4)
        XCTAssertEqual(l.values, [0, 0])
        XCTAssertEqual(l.laneForNote(ringing: [false, true]), 1)
    }

    func testWheelMovesEveryNote() {
        var l = BendLanes()
        l.steer(0.4, ringing: [true, false])
        XCTAssertEqual(l.laneForNote(ringing: [true, false]), 1)
        l.steer(0.7, ringing: [true, true])
        XCTAssertEqual(l.values, [0.7, 0.7])
        l.steer(0, ringing: [true, true])
        XCTAssertEqual(l.values, [0, 0])
        XCTAssertFalse(l.isMoving)
    }

    // The slider: squish at the end, a little past the middle on the way back, then exactly on the target.
    func testSliderMotion() {
        var m = BendMotion(), l = BendLanes(), t = 0.0
        func run(_ seconds: Double) -> (low: Double, squish: Double, settled: Double?) {
            var low = 1.0, squish = 0.0, settled: Double?
            let begin = t
            while t < begin + seconds {
                t += 1.0 / 120
                l.step(t)
                let done = m.step(toward: l.value, seconds: 1.0 / 120)
                low = min(low, m.slider)
                squish = max(squish, m.squish)
                XCTAssertLessThanOrEqual(abs(m.slider), 1)
                if done && !l.isMoving && settled == nil { settled = t - begin }
            }
            return (low, squish, settled)
        }
        l.bend(to: 1, speed: 7.2, ringing: [true, false], now: t)
        let up = run(1)
        XCTAssertGreaterThan(up.squish, 0.3)
        XCTAssertEqual(m.position, 1)
        l.release(speed: 21.6, now: t)
        let back = run(1)
        XCTAssertLessThan(back.low, -0.05)
        XCTAssertGreaterThan(back.low, -0.25)
        XCTAssertEqual(m.position, 0)
        print("SLIDER squish \(up.squish), settles \(up.settled ?? -1) s; back past the middle \(back.low), settles \(back.settled ?? -1) s")
    }

    func testBendSpeedSections() {
        XCTAssertEqual(BendSpeed.sections.count, 8)
        XCTAssertEqual(BendSpeed.sections[0], 0.04, accuracy: 1e-9)
        XCTAssertEqual(BendSpeed.sections[6], 0.207, accuracy: 1e-9)
        XCTAssertEqual(1 / (60 * BendSpeed.sections[7]), 0.02, accuracy: 1e-9)   // almost instant
        XCTAssertEqual(BendSpeed.sections, BendSpeed.sections.sorted())
        XCTAssertEqual(BendSpeed.section(0.2070056818181818), 6)   // the owner's own setting becomes the fastest
        XCTAssertEqual(BendSpeed.section(0.3), 6)                  // the old maximum too
        XCTAssertEqual(BendSpeed.section(0.12), 4)                 // the old default is a section too
        XCTAssertEqual(BendSpeed.standard, 0.12, accuracy: 0.0005)
        XCTAssertEqual(BendSpeed.section(0), 0)
        for v in BendSpeed.sections { XCTAssertEqual(BendSpeed.nearest(v), v) }
    }

    // The slider reads the curve at the time of each frame, also between two steps of the sound.
    func testValueBetweenSteps() {
        var lanes = BendLanes()
        lanes.bend(to: 1, speed: 2.4, ringing: [true, false], now: 10)
        lanes.step(10.1)
        XCTAssertGreaterThan(lanes.value(at: 10.105), lanes.value)
        XCTAssertEqual(lanes.value(at: 10.1), lanes.value, accuracy: 1e-9)
        XCTAssertEqual(lanes.value(at: 20), 1)
        lanes.step(20)
        XCTAssertEqual(lanes.value(at: 21), 1)
    }

    // Uneven steps of the sound must not make the slider uneven: in the slowest bend it follows the curve frame by frame.
    func testSliderIsEvenWhenTheSoundsStepsAreNot() {
        var lanes = BendLanes(), motion = BendMotion(), last = 0.0, steps: [Double] = []
        lanes.bend(to: 1, speed: 60 * BendSpeed.sections[0], ringing: [true, false], now: 0)
        for frame in 1...24 {
            let t = Double(frame) / 60
            lanes.step(t - (frame % 2 == 0 ? 0.002 : 0.012))      // the latest step of the sound: 2 or 12 ms ago
            _ = motion.step(toward: lanes.value(at: t), seconds: 1.0 / 60)
            steps.append(motion.slider - last)
            last = motion.slider
        }
        for i in 1..<steps.count - 1 {                              // no frame sticks out from the ones beside it
            XCTAssertEqual(steps[i], (steps[i - 1] + steps[i + 1]) / 2, accuracy: 0.0015)   // stepping with the sound gives 0.0022
        }
    }

    // Only the bend keys that are held count, in any order: both = the middle, and after an overlap the one still held wins.
    @MainActor func testBothBendKeys() {
        let piano = PianoEngine()
        let one = KeyMap.bendDown, two = KeyMap.bendUp
        func settles(_ target: Double, line: UInt = #line) {
            let end = Date(timeIntervalSinceNow: 3)
            var steady = 0
            while steady < 4 && Date() < end {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                steady = piano.bend.value == target ? steady + 1 : 0
            }
            XCTAssertEqual(piano.bend.value, target, line: line)
        }
        for (first, second, a, b) in [(one, two, -1.0, 1.0), (two, one, 1.0, -1.0)] {
            piano.handleKeyDown(first); settles(a)
            piano.handleKeyDown(second); settles(0)      // both
            piano.handleKeyUp(first); settles(b)         // the other one is still held
            piano.handleKeyDown(first); settles(0)
            piano.handleKeyUp(second); settles(a)
            piano.handleKeyUp(first); settles(0)
            piano.handleKeyDown(first); piano.handleKeyDown(second); piano.handleKeyUp(first)   // a tiny overlap
            settles(b)
            piano.handleKeyUp(second); settles(0)
        }
        for _ in 0..<5 {                                 // fast 1-2-1-2 with overlaps, and key repeat
            piano.handleKeyDown(one); piano.handleKeyDown(one); piano.handleKeyUp(two)
            piano.handleKeyDown(two); piano.handleKeyDown(two); piano.handleKeyUp(one)
        }
        settles(1)
        piano.handleKeyDown(one); settles(0)
        piano.releaseComputerKeys(); settles(0)          // the window lost the keyboard with both held
        piano.handleKeyDown(one); settles(-1)            // nothing is left over from before
        piano.releaseComputerKeys(); settles(0)
    }

    // Notes that ring glide along through the middle to the other side, and back when both keys are up.
    func testThroughTheMiddleToTheOtherSide() {
        var lanes = BendLanes()
        lanes.bend(to: -1, speed: 10, ringing: [true, false], now: 0)
        lanes.step(1)
        lanes.bend(to: 0, speed: 10, ringing: [true, false], now: 1)
        lanes.step(2)
        XCTAssertEqual(lanes.value, 0)
        XCTAssertEqual(lanes.laneForNote(ringing: [true, false]), 1)
        lanes.bend(to: 1, speed: 10, ringing: [true, true], now: 2)
        lanes.step(3)
        XCTAssertEqual(lanes.values, [1, 1])
        lanes.release(speed: 10, now: 3)
        lanes.step(4)
        XCTAssertEqual(lanes.values, [0, 0])
    }
}
