import XCTest
@testable import macPiano

final class AutomaticBendTests: XCTestCase {
    private func presets(_ names: [String], msb: Int = 0x79) -> [Preset] {
        names.enumerated().map { Preset(id: $0.offset, title: $0.element, name: $0.element, msb: msb, lsb: 0, program: $0.offset % 128) }
    }

    // The 128 sounds of Apple's list, one by one. L = linear, S = string, N = natural.
    func testEveryAppleSound() {
        let map = "LLLLLLLL" + "LLLLLLLL" + "LLLLLLNL" + "SSSSSSSS" + "NSSNSSLL" + "NNNNNNNL" + "NNLLNNLL" + "NNNNSNLL"
            + "NNNNSSSS" + "SSSSSSSS" + "LLLLLLLL" + "LLLLLLLL" + "LLLLLLLL" + "SSNNLSNS" + "LLLLLLLL" + "LLLLLLLL"
        XCTAssertEqual(map.count, 128)
        let apple = PianoEngine.appleGMPresets.filter { $0.msb == 0x79 }
        XCTAssertEqual(apple.count, 128)
        for (p, letter) in zip(apple, map) {
            let want: AutomaticBend.Pick = letter == "L" ? .linear : (letter == "S" ? .string : .natural)
            XCTAssertEqual(AutomaticBend.pick(p, builtIn: true, generalMIDI: true), want, p.title)
            // As a General MIDI soundfont with the same names, the result must be the same.
            XCTAssertEqual(AutomaticBend.pick(p, builtIn: false, generalMIDI: true), want, p.title)
        }
        // Every program is in the table exactly once.
        XCTAssertEqual(AutomaticBend.programs.flatMap { Array($0.range) }, Array(0...127))
        XCTAssertEqual(AutomaticBend.pick(Preset(id: 0, title: "", name: "Jazz Guitar Kit", msb: 0x78, lsb: 0, program: 26), builtIn: true, generalMIDI: true), .linear)
    }

    // F = a held bend fades (plucked and struck sounds), . = it keeps its level.
    func testFadeOfEveryAppleSound() {
        let map = "FFFFFFFF" + "FFFFFFFF" + "........" + "FFFFFFFF" + "FFFFFF.." + ".....FFF" + "........" + "........"
            + "........" + "........" + "........" + "........" + "........" + "FFFFF..." + "FFFFFFF." + "........"
        XCTAssertEqual(map.count, 128)
        for (p, letter) in zip(PianoEngine.appleGMPresets.filter { $0.msb == 0x79 }, map) {
            XCTAssertEqual(AutomaticBend.sound(p, builtIn: true, generalMIDI: true).fades, letter == "F", p.title)
            XCTAssertEqual(AutomaticBend.sound(p, builtIn: false, generalMIDI: true).fades, letter == "F", p.title)
        }
    }

    func testFadeByName() {
        let fades = ["Clean Guitar", "Lead Guitar", "Banjo", "Fingered Bass", "Slap Bs.", "Upright Bass", "Acoustic Bass", "Acoustic Bs.", "Fretless Bass", "Double Bass", "Orchestral Harp",
                     "Pizzicato Strings", "Violin Pizz", "Koto", "Grand Piano", "FM Electric Piano", "Rhodes", "Harpsichord", "Vibraphone", "12-str.Gt", "Kalimba"]
        let holds = ["Alto Sax", "MutedTrumpet", "Bass Trombone", "French Horns", "Flute", "Bass Clarinet", "Choir Aahs", "Vox", "Violin", "Slow Strings",
                     "Contrabass", "Double Bass Arco", "Hammond 2", "Accordion", "Harmonica", "Blues Harp", "Bagpipe", "Synth Bass 2", "Acid Bass",
                     "Syn.Strings1", "Choir Pad", "Bass & Lead", "Voice Lead", "Bowed Vibes"]
        for n in fades { XCTAssertEqual(AutomaticBend.sound(name: n)?.fades, true, n) }
        for n in holds { XCTAssertEqual(AutomaticBend.sound(name: n)?.fades, false, n) }
        let unknown = Preset(id: 0, title: "", name: "MA2_34", msb: 0x79, lsb: 0, program: 25)
        XCTAssertFalse(AutomaticBend.sound(unknown, builtIn: false, generalMIDI: false).fades)
        XCTAssertTrue(AutomaticBend.sound(unknown, builtIn: false, generalMIDI: true).fades)
    }

    func testNames() {
        let want: [(AutomaticBend.Pick?, [String])] = [
            (.linear, ["Upright Piano KW", "Hammond 2", "Rhodes", "Wurli", "E.Piano 1", "Harpsichord", "MA5A_AHarpsi", "Stage Keys",
                       "Synth Bass 2", "SynthBass101", "MA5_SynBass2", "Syn.Strings1", "Synth Voice", "Synth Brass", "Choir Pad", "Bass & Lead",
                       "Voice Lead", "Square Whistle 1", "Triangle Bass 1", "Acid Bass", "Steel Drums", "Concert Bass Drum", "Guitar Fret Noise"]),
            (.string, ["Clean GUITAR 2", "Steel Guitar", "htsfms_NyGtr", "DistortionGt", "12-str.Gt", "Lead Guitar", "Leading Guitar", "Fingered Bass", "Fender Jazz Bass",
                       "Slap Bs.", "Acoustic Bass Guitar", "Banjo", "Ukulele", "Mandolin", "French Horns", "Fr.Horn 2", "Solo French Horn", "English Horn",
                       "Flute", "Alto Flute", "Oboe", "Bassoon", "Bass Clarinet", "Piccolo", "Recorder", "Woodwind Choir"]),
            (.natural, ["Violin", "Viola", "Cello", "Fiddle", "Slow Strings", "Orchestral Harp", "Fretless Bass", "Upright Bass", "Acoustic Bass",
                        "Acoustic Bs.", "Double Bass", "Contrabass", "MA7_ContraBs", "MA7_AcoBass", "Alto Sax", "MA5A_ATrumpet", "MutedTrumpet", "Bass Trombone", "Tuba", "Flugelhorn",
                        "Horn Section", "Brass 1", "Choir Aahs", "MA7_ChoirAah", "Voice Oohs", "Female Vocals", "Vox", "Lap Steel Guitar", "Harmonica"]),
            (nil, ["", "New Preset7", "MA2_34", "Leading", "Loud Cloud", "Bassline", "Harpy", "Percy"]),
        ]
        for (pick, names) in want { for n in names { XCTAssertEqual(AutomaticBend.pick(name: n), pick, n) } }
    }

    func testSoundfontsWithAndWithoutTheGeneralMIDIList() {
        var names = PianoEngine.appleGMPresets.filter { $0.msb == 0x79 }.map(\.name)
        XCTAssertTrue(AutomaticBend.isGeneralMIDI(presets(names)))
        names[33] = "MA2_34"; names[85] = "Solo Vox"
        let gm = presets(names)
        XCTAssertTrue(AutomaticBend.isGeneralMIDI(gm))
        XCTAssertEqual(AutomaticBend.pick(gm[33], builtIn: false, generalMIDI: true), .string)
        XCTAssertEqual(AutomaticBend.pick(gm[85], builtIn: false, generalMIDI: true), .linear)
        XCTAssertEqual(AutomaticBend.pick(gm[33], builtIn: false, generalMIDI: false), .linear)
        // 128 sounds, but not that list; and a small soundfont.
        XCTAssertFalse(AutomaticBend.isGeneralMIDI(presets((0..<128).map { "Patch \($0)" })))
        XCTAssertFalse(AutomaticBend.isGeneralMIDI(presets(names.reversed())))
        XCTAssertFalse(AutomaticBend.isGeneralMIDI(presets(["Grand Piano", "Violin"])))
        XCTAssertFalse(AutomaticBend.isGeneralMIDI([]))
    }
}
