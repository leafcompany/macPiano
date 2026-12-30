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
        XCTAssertEqual(BendSpeed.sections.count, 7)
        XCTAssertEqual(BendSpeed.sections[0], 0.04, accuracy: 1e-9)
        XCTAssertEqual(BendSpeed.sections[BendSpeed.sections.count - 1], 0.207, accuracy: 1e-9)
        XCTAssertEqual(BendSpeed.section(0.2070056818181818), 6)   // the owner's own setting becomes the fastest
        XCTAssertEqual(BendSpeed.section(0.3), 6)                  // the old maximum too
        XCTAssertEqual(BendSpeed.section(0.12), 4)                 // the old default is a section too
        XCTAssertEqual(BendSpeed.standard, 0.12, accuracy: 0.0005)
        XCTAssertEqual(BendSpeed.section(0), 0)
        for v in BendSpeed.sections { XCTAssertEqual(BendSpeed.nearest(v), v) }
    }
}
