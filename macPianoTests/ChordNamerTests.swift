import XCTest
@testable import macPiano

final class ChordNamerTests: XCTestCase {
    func testTooFewNotesGivesNoName() {
        XCTAssertNil(ChordNamer.name(notes: [60, 64], major7Style: 1))
        XCTAssertNil(ChordNamer.name(notes: [], major7Style: 1))
    }

    func testMajorTriadIsNamedByRoot() {
        XCTAssertEqual(ChordNamer.name(notes: [60, 64, 67], major7Style: 1), "C")
    }

    func testDominantSeventh() {
        XCTAssertEqual(ChordNamer.name(notes: [60, 64, 67, 70], major7Style: 1), "C7")
    }

    func testMajorSeventhStyles() {
        XCTAssertEqual(ChordNamer.name(notes: [60, 64, 67, 71], major7Style: 1), "Cmaj7")
        XCTAssertEqual(ChordNamer.name(notes: [60, 64, 67, 71], major7Style: 0), "C" + ChordNamer.delta + "7")
    }

    func testInversionIsShownAsSlashChord() {
        // D F G B: G7 over D, not Dm6(11)
        XCTAssertEqual(ChordNamer.name(notes: [62, 65, 67, 71], major7Style: 1), "G7/D")
    }

    private func name(_ notes: [Int]) -> String? { return ChordNamer.name(notes: notes, major7Style: 0) }

    // Liz: never "add", the added notes go in parentheses, together with the alterations.
    func testAddedNotesAreInParentheses() {
        XCTAssertEqual(name([60, 64, 67, 74]), "C(9)")
        XCTAssertEqual(name([60, 64, 67, 70, 74]), "C9")                       // with the minor 7th
        XCTAssertEqual(name([60, 63, 67, 74]), "Cm(9)")
        XCTAssertEqual(name([60, 64, 65, 67]), "C(11)")
        XCTAssertEqual(name([60, 61, 62, 63, 64, 65, 66, 67]), "C(9,11,♭9,♯9,♯11)")
        XCTAssertEqual(name([60, 63, 66, 69, 74]), "C°7(9)")
        XCTAssertEqual(name([60, 63, 66, 70, 77]), "Cø7(11)")
    }

    func testOrdinaryNamesAreUnchanged() {
        let expected: [(String, [Int])] = [
            ("C", [60, 64, 67]), ("Cm", [60, 63, 67]), ("C°", [60, 63, 66]), ("C+", [60, 64, 68]),
            ("C6", [60, 64, 67, 69]), ("C6/9", [60, 64, 67, 69, 74]), ("Csus4", [60, 65, 67]), ("Csus2", [60, 62, 67]),
            ("C7", [60, 64, 67, 70]), ("CΔ7", [60, 64, 67, 71]), ("Cm7", [60, 63, 67, 70]), ("CmΔ7", [60, 63, 67, 71]),
            ("Cø7", [60, 63, 66, 70]), ("C°7", [60, 63, 66, 69]), ("C7sus4", [60, 65, 67, 70]),
            ("CΔ9", [60, 64, 67, 71, 74]), ("Cm9", [60, 63, 67, 70, 74]), ("Cm11", [60, 63, 67, 70, 74, 77]),
            ("C13", [60, 64, 67, 70, 74, 81]), ("C7♭9", [60, 64, 67, 70, 73]), ("C7♯9", [60, 64, 67, 70, 75]),
            ("C7♭5", [60, 64, 66, 70]), ("C13(♭9,♯11)", [60, 64, 67, 70, 73, 78, 81]), ("C7alt", [60, 64, 70, 73, 75, 80]),
            ("C/E", [64, 67, 72]), ("C/G", [55, 60, 64]), ("C7/B♭", [58, 60, 64, 67]), ("C7♭9/E", [52, 55, 58, 60, 61]),
            ("A♭7♭9/C", [60, 63, 66, 68, 69]), ("G♭7alt/E", [52, 55, 58, 60, 61, 66, 69]),
        ]
        for (n, notes) in expected { XCTAssertEqual(name(notes), n) }
    }

    // 8 or more different notes: the lowest one is the root, whatever the others are.
    func testVeryComplicatedChordsAreNamedFromTheLowestNote() {
        for bits in 1..<4096 {
            let pcs = (0..<12).filter { bits >> $0 & 1 == 1 }
            if pcs.count < ChordNamer.complicated { continue }
            for bass in pcs {
                let n = ChordNamer.name(notes: [36 + bass] + pcs.map { 60 + $0 }, major7Style: 0) ?? ""
                let root = NoteNames.pitchClass(bass, sharps: false)
                XCTAssertTrue(n.hasPrefix(root), "\(pcs) over \(bass): \(n)")
                XCTAssertFalse(n.contains("/") && !n.contains("6/9"), n)
                XCTAssertFalse(n.contains("add"), n)
            }
        }
    }

    func testAllTwelveNotes() {
        let rest = "Δ13(11,♭9,♯9,♯11,♭13,♯13)"
        XCTAssertEqual(name(Array(60...71)), "C" + rest)
        XCTAssertEqual(name(Array(63...74)), "E♭" + rest)
        XCTAssertEqual(ChordNamer.name(notes: Array(63...74), major7Style: 0, sharps: true), "D♯" + rest)
        XCTAssertEqual(name([42] + Array(60...71)), "G♭" + rest)                // the lowest pitch, any octave
        XCTAssertEqual(name((0..<12).map { 33 + $0 * 7 }), "A" + rest)          // spread over seven octaves
        XCTAssertEqual(ChordNamer.name(notes: Array(60...71), major7Style: 1), "Cmaj13(11,♭9,♯9,♯11,♭13,♯13)")
    }

    func testOctaveDoublingDoesNotChangeTheName() {
        XCTAssertEqual(ChordNamer.name(notes: [48, 60, 64, 67, 76], major7Style: 1),
                       ChordNamer.name(notes: [60, 64, 67], major7Style: 1))
    }
}

final class AccidentalsTests: XCTestCase {
    func testKeyNamesFromTranspose() {
        XCTAssertEqual(NoteNames.spoken(keyName: "E" + NoteNames.flat), "E flat")
        XCTAssertEqual(NoteNames.spoken(keyName: "F" + NoteNames.sharp), "F sharp")
        XCTAssertEqual(NoteNames.spoken(keyName: "C"), "C")
        XCTAssertEqual(NoteNames.keyName(transpose: 0), "C")
        XCTAssertEqual(NoteNames.keyName(transpose: 3), "E" + NoteNames.flat)
        XCTAssertEqual(NoteNames.keyName(transpose: 3, sharps: true), "D" + NoteNames.sharp)
        XCTAssertEqual(NoteNames.keyName(transpose: -2), "B" + NoteNames.flat)
        XCTAssertEqual(NoteNames.keyName(transpose: -2, sharps: true), "A" + NoteNames.sharp)
        XCTAssertEqual(NoteNames.keyName(transpose: 12), "C")
        XCTAssertEqual(NoteNames.keyName(transpose: -12), "C")
        XCTAssertEqual(NoteNames.keyName(transpose: 6), "G" + NoteNames.flat)
        XCTAssertEqual(NoteNames.keyName(transpose: 6, sharps: true), "F" + NoteNames.sharp)
    }

    func testPickingAKeyKeepsTheOctaveRange() {
        XCTAssertEqual(NoteNames.transpose(forKey: 7, current: 3), 7)     // +3 then G
        XCTAssertEqual(NoteNames.transpose(forKey: 7, current: -5), -5)   // -5 is already G
        XCTAssertEqual(NoteNames.transpose(forKey: 7, current: -3), -5)
        XCTAssertEqual(NoteNames.transpose(forKey: 0, current: 12), 12)   // C stays an octave up
        XCTAssertEqual(NoteNames.transpose(forKey: 0, current: -12), -12)
        XCTAssertEqual(NoteNames.transpose(forKey: 0, current: 5), 0)
        XCTAssertEqual(NoteNames.transpose(forKey: 6, current: 0), 6)     // tie goes up
        for current in -12...12 {
            for pc in 0..<12 {
                let v = NoteNames.transpose(forKey: pc, current: current)
                XCTAssertTrue((-12...12).contains(v))
                XCTAssertEqual(((v % 12) + 12) % 12, pc)
            }
        }
    }

    func testSignedLabel() {
        XCTAssertEqual(NoteNames.signed(3), "+3")
        XCTAssertEqual(NoteNames.signed(-2), "-2")
        XCTAssertEqual(NoteNames.signed(0), "0")
    }

    func testNoteNamesWithAccidentalsAndLogicOctaves() {
        XCTAssertEqual(PianoEngine.noteName(60), "C3")
        XCTAssertEqual(PianoEngine.noteName(63), "E" + NoteNames.flat + "3")
        XCTAssertEqual(PianoEngine.noteName(63, sharps: true), "D" + NoteNames.sharp + "3")
        XCTAssertEqual(PianoEngine.noteName(63, middleC: 4), "E" + NoteNames.flat + "4")
        XCTAssertEqual(PianoEngine.noteName(-3), "A-3")   // below note 0 must not crash
    }

    func testChordRootsAndSlashBassFollowAccidentals() {
        let abmaj7 = [56, 60, 63, 67]   // A-flat C E-flat G: A-flat maj7
        XCTAssertEqual(ChordNamer.name(notes: abmaj7, major7Style: 1), "A" + NoteNames.flat + "maj7")
        XCTAssertEqual(ChordNamer.name(notes: abmaj7, major7Style: 1, sharps: true), "G" + NoteNames.sharp + "maj7")
        // slash chord: the bass name follows the setting too (A-flat major over E-flat)
        let slash = [63, 68, 72]
        XCTAssertEqual(ChordNamer.name(notes: slash, major7Style: 1), "A" + NoteNames.flat + "/E" + NoteNames.flat)
        XCTAssertEqual(ChordNamer.name(notes: slash, major7Style: 1, sharps: true), "G" + NoteNames.sharp + "/D" + NoteNames.sharp)
    }
}

final class KeyStepperTextTests: XCTestCase {
    func testPlaceholderAtDefault() {
        XCTAssertEqual(NoteNames.stepperText(transpose: 0, keyMode: false), "Transpose")
        XCTAssertEqual(NoteNames.stepperText(transpose: 0, keyMode: true), "Key")
    }

    func testValueOtherwise() {
        XCTAssertEqual(NoteNames.stepperText(transpose: 3, keyMode: false), "+3")
        XCTAssertEqual(NoteNames.stepperText(transpose: -2, keyMode: false), "-2")
        XCTAssertEqual(NoteNames.stepperText(transpose: 3, keyMode: true), "E" + NoteNames.flat)
        XCTAssertEqual(NoteNames.stepperText(transpose: 3, keyMode: true, sharps: true), "D" + NoteNames.sharp)
        XCTAssertEqual(NoteNames.stepperText(transpose: 12, keyMode: true), "C")
    }
}
