import XCTest
@testable import macPiano

// 1.0.4: experimental 'Extra keys for JIS keyboards': like ISO without the ` key. Same physical keys (30, 42),
// printed [ and ] on a JIS keyboard.
final class JISKeysTests: XCTestCase {
    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "macPianoTests." + UUID().uuidString)! }

    func testFlagDefaultsOffAndTexts() {
        let f = ExperimentalFlags(defaults: freshDefaults())
        XCTAssertFalse(f.isOn(.jisKeys))
        XCTAssertEqual(f.extraKeys, .none)
        XCTAssertEqual(ExperimentalFlag.jisKeys.key, "x.jisKeys")
        XCTAssertEqual(ExperimentalFlag.jisKeys.title, "Extra keys for JIS keyboards")
        XCTAssertEqual(ExperimentalFlag.jisKeys.category, .keyboard)
    }

    func testChromaticMappingByPhysicalKey() {
        XCTAssertEqual(KeyMap.offset(for: 30, scale: nil, extra: .jis), 18)   // [ on JIS = F#
        XCTAssertEqual(KeyMap.offset(for: 42, scale: nil, extra: .jis), 19)   // ] on JIS = G
        XCTAssertNil(KeyMap.offset(for: 50, scale: nil, extra: .jis))         // no ` key on JIS
        XCTAssertEqual(KeyMap.offset(for: 39, scale: nil, extra: .jis), 17)   // the key after ; is unchanged
        XCTAssertNil(KeyMap.offset(for: 30, scale: nil))                      // off: unmapped
        XCTAssertNil(KeyMap.offset(for: 42, scale: nil))
    }

    func testPolicyAndPolledKeys() {
        XCTAssertEqual(Set(ExtraKeys.jis.codes), [30, 42])                    // what the poll watches
        XCTAssertEqual(Set(ExtraKeys.iso.codes), [50, 30, 42])
        XCTAssertEqual(ExtraKeys.none.codes, [])
        for code in ExtraKeys.jis.codes {
            XCTAssertTrue(KeyInputPolicy.isActiveKey(code, sustainKey: 0, extra: .jis))
            XCTAssertFalse(KeyInputPolicy.isActiveKey(code, sustainKey: 0))
        }
        XCTAssertFalse(KeyInputPolicy.isActiveKey(50, sustainKey: 0, extra: .jis))
    }

    func testScaleMappingFollowsISO() {
        for id in ["major-ionian", "minor-pentatonic", "bebop-dominant"] {
            let scale = Scale.find(id)!
            XCTAssertNil(KeyMap.offset(for: 30, scale: scale, extra: .jis))   // black key: silent in scale mode
            XCTAssertEqual(KeyMap.offset(for: 42, scale: scale, extra: .jis), scale.offset(step: 11))
            XCTAssertEqual(KeyMap.offset(for: 42, scale: scale, extra: .jis), KeyMap.offset(for: 42, scale: scale, extra: .iso))
            XCTAssertNil(KeyMap.offset(for: 50, scale: scale, extra: .jis))
            XCTAssertNil(KeyMap.offset(for: 42, scale: scale))
        }
    }

    func testLettersAreTheJISLegends() {
        XCTAssertEqual(KeyMap.label(forOffset: 17, extra: .jis), ":")
        XCTAssertEqual(KeyMap.label(forOffset: 18, extra: .jis), "[")
        XCTAssertEqual(KeyMap.label(forOffset: 19, extra: .jis), "]")
        XCTAssertNil(KeyMap.label(forOffset: -1, extra: .jis))
        XCTAssertEqual(KeyMap.label(forOffset: 0, extra: .jis), "A")
        XCTAssertEqual(KeyMap.label(forOffset: 17), "'")                      // off and ISO keep '
        XCTAssertEqual(KeyMap.label(forOffset: 17, extra: .iso), "'")
        let major = Scale.find("major-ionian")!
        XCTAssertNil(major.letterStep(for: 59, base: 60, extra: .jis))
        XCTAssertEqual(major.letterStep(for: 79, base: 60, extra: .jis), 11)
        XCTAssertNil(major.letterStep(for: 79, base: 60, extra: .none))
        XCTAssertEqual(KeyMap.scaleLabel(step: 11, extra: .jis), "]")
        XCTAssertEqual(KeyMap.scaleLabel(step: 10, extra: .jis), ":")
        XCTAssertNil(KeyMap.scaleLabel(step: -1, extra: .jis))
        for i in 0...10 { XCTAssertEqual(KeyMap.scaleLabel(step: i), KeyMap.scaleLabels[i]) }
    }

    // A keyboard is ISO or JIS: turning one on turns the other off.
    func testTogglesAreExclusive() {
        let d = freshDefaults()
        let f = ExperimentalFlags(defaults: d)
        f.set(.isoKeys, true)
        XCTAssertEqual(f.extraKeys, .iso)
        f.set(.jisKeys, true)
        XCTAssertEqual(f.extraKeys, .jis)
        XCTAssertFalse(f.isOn(.isoKeys))
        XCTAssertFalse(ExperimentalFlags(defaults: d).isOn(.isoKeys))         // saved too
        f.set(.isoKeys, true)
        XCTAssertEqual(f.extraKeys, .iso)
        XCTAssertFalse(f.isOn(.jisKeys))
        f.set(.isoKeys, false)                                                // turning one off leaves the other off
        XCTAssertEqual(f.extraKeys, .none)
        d.set(true, forKey: "x.isoKeys")                                      // both saved by hand: JIS wins
        d.set(true, forKey: "x.jisKeys")
        XCTAssertEqual(ExperimentalFlags(defaults: d).extraKeys, .jis)
    }

    @MainActor func testEngine() {
        let piano = PianoEngine()
        let flags = ExperimentalFlags.shared
        let savedFlags = (flags.isOn(.isoKeys), flags.isOn(.jisKeys))
        let saved = (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose)
        let savedOctave = piano.octaveShift
        defer {
            flags.set(.jisKeys, savedFlags.1)
            flags.set(.isoKeys, savedFlags.0)
            (piano.settings.keyboardRange, piano.settings.scaleID, piano.settings.touchMode, piano.settings.transpose) = saved
            piano.octaveShift = savedOctave
            piano.panic()
        }
        piano.settings.touchMode = false
        piano.settings.keyboardRange = KeyboardRange.wide.rawValue
        piano.settings.scaleID = ""
        piano.settings.transpose = 0
        piano.octaveShift = 0                                                 // base 60
        func played() -> Set<Int> {
            for c in [50, 30, 42] as [UInt16] { piano.handleKeyDown(c) }
            let notes = piano.activeNotes
            for c in [50, 30, 42] as [UInt16] { piano.handleKeyUp(c) }
            XCTAssertEqual(piano.activeNotes, [])                             // no stuck notes
            return Set(notes)
        }
        flags.set(.isoKeys, false)
        flags.set(.jisKeys, false)
        XCTAssertEqual(played(), [])
        flags.set(.jisKeys, true)
        XCTAssertEqual(played(), [78, 79])                                    // F#4 G4, nothing from key 50
        piano.settings.scaleID = "major-ionian"
        XCTAssertEqual(played(), [79])
        piano.settings.scaleID = ""
        flags.set(.isoKeys, true)
        XCTAssertEqual(played(), [59, 78, 79])                                // ISO as before
    }
}
