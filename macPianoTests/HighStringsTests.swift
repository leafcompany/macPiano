import AVFoundation
import XCTest
@testable import macPiano

final class HighStringsTests: XCTestCase {
    private func preset(_ name: String, _ program: Int, msb: Int = 0x79) -> Preset {
        return Preset(id: 0, title: name, name: name, msb: msb, lsb: 0, program: program)
    }

    func testApplesAcousticPianosGoByNumber() {
        for program in 0..<128 {
            XCTAssertEqual(HighStrings.isAcousticPiano(preset("x", program), builtIn: true, generalMIDI: true), [0, 1, 3].contains(program), "\(program)")
        }
        XCTAssertFalse(HighStrings.isAcousticPiano(preset("Standard Kit", 0, msb: 0x78), builtIn: true, generalMIDI: true))
    }

    func testSoundfontsGoByName() {
        for name in ["Grand Piano", "Bright Grand Piano", "Honky-Tonk Piano", "Acoustic Piano", "Dark Grand", "YDP Grand Piano", "Upright Piano KW", "Steinway Grand"] {
            XCTAssertTrue(HighStrings.isAcousticPiano(preset(name, 40), builtIn: false, generalMIDI: false), name)
        }
        for name in ["Electric Grand Piano", "E. Piano 1", "DX7 Electric Piano", "FM Electric Piano", "Tine Electric Piano", "MA7_EP", "Harpsichord", "Clavinet",
                     "Piano & Str.-Sus", "Piano & FM EP", "Bell Piano", "Synth Piano", "Toy Piano", "Rock Organ", "Violin"] {
            XCTAssertFalse(HighStrings.isAcousticPiano(preset(name, 0), builtIn: false, generalMIDI: true), name)
        }
        // "Upright" and "Grand" alone aren't enough: basses, harps, organs...
        for name in ["Upright Bass", "Upright Bass 1", "Uprt Bass", "Upright Basses", "Uprightbass", "Upright Contrabass", "Upright Slap", "Acoustic Bass", "Double Bass",
                     "Upright Bass & Piano", "Piano Bass", "Bass & Piano", "Grand Harp", "Grand Organ", "Grand Strings", "Piano Pad", "Thumb Piano"] {
            for generalMIDI in [false, true] {
                XCTAssertFalse(HighStrings.isAcousticPiano(preset(name, 0), builtIn: false, generalMIDI: generalMIDI), name)
            }
        }
        for name in ["Upright", "Upright Piano", "Concert Grand", "Pianoforte", "Fortepiano", "Felt Piano"] {
            XCTAssertTrue(HighStrings.isAcousticPiano(preset(name, 0), builtIn: false, generalMIDI: false), name)
        }
        // Only a brand: piano makers count, makers of everything only with the number of a piano.
        for name in ["Steinway", "Steinway D", "Bösendorfer Imperial", "Bechstein", "Fazioli F308"] {
            XCTAssertTrue(HighStrings.isAcousticPiano(preset(name, 40), builtIn: false, generalMIDI: false), name)
        }
        for name in ["Yamaha", "Kawai EX", "Salamander C5"] {
            XCTAssertTrue(HighStrings.isAcousticPiano(preset(name, 0, msb: 0), builtIn: false, generalMIDI: false), name)
            XCTAssertFalse(HighStrings.isAcousticPiano(preset(name, 40), builtIn: false, generalMIDI: false), name)
        }
        for name in ["Yamaha C7", "Yamaha C1", "Yamaha CFX", "Yamaha CFIIIS", "Yamaha U1", "Yamaha U3"] {   // its real pianos
            XCTAssertTrue(HighStrings.isAcousticPiano(preset(name, 40), builtIn: false, generalMIDI: false), name)
        }
        for name in ["Yamaha DX7", "Yamaha CS-80", "Yamaha CP70", "Yamaha CP80", "Yamaha Organ", "Yamaha Strings", "Yamaha SY77", "Yamaha Sax"] {
            XCTAssertFalse(HighStrings.isAcousticPiano(preset(name, 0), builtIn: false, generalMIDI: true), name)
        }
        XCTAssertFalse(HighStrings.isAcousticPiano(preset("Upright", 32), builtIn: false, generalMIDI: true))   // the number of a bass
        // Liz: acoustic, upright and double bass are the same instrument.
        for name in ["Upright Bass", "Upright Basses", "Acoustic Bass", "Double Bass"] {
            XCTAssertEqual(AutomaticBend.sound(name: name), AutomaticBend.sound(name: "Double Bass"), name)
            XCTAssertEqual(AutomaticBend.sound(name: name)?.pick, .natural, name)
        }
        // A name that says nothing: the number, only if the file follows the General MIDI list.
        XCTAssertTrue(HighStrings.isAcousticPiano(preset("Preset 1", 0), builtIn: false, generalMIDI: true))
        XCTAssertFalse(HighStrings.isAcousticPiano(preset("Preset 1", 0), builtIn: false, generalMIDI: false))
    }

    func testOnlyShorterReleasesChange() throws {
        func layer(_ release: Double) -> [String: Any] {
            func stage(_ n: Int, _ time: Double) -> [String: Any] { return ["stage": n, "time": time] }
            func envelope(_ id: Int, _ stages: [[String: Any]]) -> [String: Any] { return ["ID": id, "Stages": stages] }
            return ["ID": 0, "Zones": [["waveform": 7], ["waveform": 8]], "Envelopes": [envelope(0, [stage(3, 20), stage(5, release)]), envelope(1, [stage(5, 0.1)])]]
        }
        func releases(_ state: [String: Any]?) -> [[Double]] {
            let layers = (state?["Instrument"] as? [String: Any])?["Layers"] as? [[String: Any]] ?? []
            return layers.map { l in (l["Envelopes"] as? [[String: Any]] ?? []).flatMap { ($0["Stages"] as? [[String: Any]] ?? []).compactMap { $0["time"] as? Double } } }
        }
        let new = SamplerState.edit(["Instrument": ["Layers": [layer(0.99), layer(5)], "Banks": ["a": [7, 8, 7, 9]]]], HighStrings.soften)
        XCTAssertEqual(releases(new), [[20, HighStrings.release, 0.1], [20, 5, 0.1]])
        XCTAssertEqual((new?["Instrument"] as? [String: Any])?["Banks"] as? [String: [Int]], ["a": [7, 8]])   // each needed sample once
        XCTAssertNil(SamplerState.edit(["Instrument": ["Layers": [layer(5)], "Banks": ["a": [7]]]], HighStrings.soften))
        XCTAssertNil(SamplerState.edit([:], HighStrings.soften))
    }

    // Apple's piano, silently: a high note rings on after its release, clearly softer than with the pedal, and is gone soon.
    func testReleasedHighNoteIsBetweenDampedAndPedal() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441))
        let engine = AVAudioEngine()
        let samplers = (0..<3).map { _ in AVAudioUnitSampler() }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 441)
        for sampler in samplers {
            engine.attach(sampler)
            engine.connect(sampler, to: engine.mainMixerNode, format: format)
        }
        try engine.start()
        var levels: [[Double]] = []
        for (i, sampler) in samplers.enumerated() {   // damped, high strings, pedal
            try sampler.loadSoundBankInstrument(at: PianoEngine.appleGM, program: 0, bankMSB: 0x79, bankLSB: 0)
            if i == 1 { sampler.auAudioUnit.fullState = try XCTUnwrap(sampler.auAudioUnit.fullState.flatMap { SamplerState.edit($0, HighStrings.soften) }) }
            if i == 2 { sampler.sendController(64, withValue: 127, onChannel: 0) }
            var level: [Double] = []
            for step in 0..<150 {
                if step == 0 { sampler.startNote(96, withVelocity: 100, onChannel: 0) }
                if step == 20 { sampler.stopNote(96, onChannel: 0) }
                _ = try engine.renderOffline(441, to: buffer)
                let data = try XCTUnwrap(buffer.floatChannelData)[0]
                level.append(10 * log10((0..<441).reduce(1e-12) { $0 + Double(data[$1] * data[$1]) } / 441))
            }
            levels.append(level)
            sampler.volume = 0
        }
        for step in 0..<19 { XCTAssertEqual(levels[0][step], levels[1][step], accuracy: 0.01) }   // while the key is down
        XCTAssertGreaterThan(levels[1][50], levels[0][50] + 12)    // 0.3 s after the release
        XCTAssertLessThan(levels[1][50], levels[2][50] - 5)
        XCTAssertLessThan(levels[1][149], levels[1][18] - 35)
    }

    // Apple's piano, silently: every key a little further to the right than the one before, the same loudness, and mono stays full.
    func testStereoPianoLeansWithTheKeys() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441))
        func levels(stereo: Bool) throws -> [(left: Double, right: Double, mono: Double)] {
            let engine = AVAudioEngine(), sampler = AVAudioUnitSampler()
            engine.attach(sampler)
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 441)
            engine.connect(sampler, to: engine.mainMixerNode, format: format)
            try engine.start()
            try sampler.loadSoundBankInstrument(at: PianoEngine.appleGM, program: 0, bankMSB: 0x79, bankLSB: 0)
            if stereo { sampler.auAudioUnit.fullState = try XCTUnwrap(sampler.auAudioUnit.fullState.flatMap { SamplerState.edit($0, PianoStereo.spread) }) }
            return try stride(from: 21, through: 120, by: 9).map { note in
                var left = 0.0, right = 0.0, mono = 0.0
                for step in 0..<70 {
                    if step == 0 { sampler.startNote(UInt8(note), withVelocity: 100, onChannel: 0) }
                    if step == 15 { sampler.stopNote(UInt8(note), onChannel: 0) }
                    _ = try engine.renderOffline(441, to: buffer)
                    let data = try XCTUnwrap(buffer.floatChannelData)
                    for i in 0..<441 {
                        let l = Double(data[0][i]), r = Double(data[1][i])
                        left += l * l; right += r * r; mono += (l + r) * (l + r) / 4
                    }
                }
                return (left, right, mono)
            }
        }
        let plain = try levels(stereo: false), stereo = try levels(stereo: true)
        var last = -100.0
        for (p, s) in zip(plain, stereo) {
            XCTAssertEqual(p.left, p.right, accuracy: p.left * 0.001)                                     // Apple's is mono
            XCTAssertEqual(10 * log10((s.left + s.right) / (p.left + p.right)), 0, accuracy: 0.1)
            XCTAssertEqual(10 * log10(s.mono / p.mono), 0, accuracy: 1)
            let lean = 10 * log10(s.right / s.left)
            XCTAssertGreaterThan(lean, last)
            XCTAssertLessThan(abs(lean), 10)
            last = lean
        }
    }

    func testStereoPianosStayAsTheyAre() {
        var layers: [[String: Any]] = [["Connections": [[String: Any]](), "pan": -40.0], ["Connections": [[String: Any]](), "pan": 40.0]]
        XCTAssertFalse(PianoStereo.spread(&layers))
        layers = [["Connections": [[String: Any]]()]]
        XCTAssertTrue(PianoStereo.spread(&layers))
        XCTAssertEqual((layers[0]["Connections"] as? [[String: Any]])?.count, 1)
    }

    func testChurchOrgansGoByNumberAndName() {
        for program in 0..<128 {
            XCTAssertEqual(OrganStereo.isChurchOrgan(preset("x", program), builtIn: true, generalMIDI: true), program == 19, "\(program)")
        }
        for name in ["Church Organ", "Pipe Organ 2", "Cathedral Organ"] { XCTAssertTrue(OrganStereo.isChurchOrgan(preset(name, 5), builtIn: false, generalMIDI: false), name) }
        for name in ["Rock Organ", "Hammond 1", "Reed Organ", "Church Bells", "Pan Pipes"] { XCTAssertFalse(OrganStereo.isChurchOrgan(preset(name, 19), builtIn: false, generalMIDI: true), name) }
    }

    // Apple's church organ, silently: C side left, C# side right, the biggest pipes outside, as loud as before.
    func testChurchOrganPipesHaveTheirPlace() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441))
        func levels(stereo: Bool) throws -> [(left: Double, right: Double, mono: Double)] {
            let engine = AVAudioEngine(), sampler = AVAudioUnitSampler()
            engine.attach(sampler)
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 441)
            engine.connect(sampler, to: engine.mainMixerNode, format: format)
            try engine.start()
            try sampler.loadSoundBankInstrument(at: PianoEngine.appleGM, program: 19, bankMSB: 0x79, bankLSB: 0)
            if stereo { sampler.auAudioUnit.fullState = try XCTUnwrap(sampler.auAudioUnit.fullState.flatMap { SamplerState.edit($0) { KeyPlaces.spread(&$0, OrganStereo.pan) } }) }
            return try [36, 37, 52, 53, 60, 61, 73, 74, 96, 97].map { note in
                var left = 0.0, right = 0.0, mono = 0.0
                for step in 0..<90 {
                    if step == 0 { sampler.startNote(UInt8(note), withVelocity: 100, onChannel: 0) }
                    if step == 20 { sampler.stopNote(UInt8(note), onChannel: 0) }
                    _ = try engine.renderOffline(441, to: buffer)
                    let data = try XCTUnwrap(buffer.floatChannelData)
                    for i in 0..<441 {
                        let l = Double(data[0][i]), r = Double(data[1][i])
                        left += l * l; right += r * r; mono += (l + r) * (l + r) / 4
                    }
                }
                return (left, right, mono)
            }
        }
        let plain = try levels(stereo: false), stereo = try levels(stereo: true)
        let leans = stereo.map { 10 * log10($0.right / $0.left) }
        for (i, lean) in leans.enumerated() {
            XCTAssertEqual(10 * log10((stereo[i].left + stereo[i].right) / (plain[i].left + plain[i].right)), 0, accuracy: 0.1)
            XCTAssertEqual(10 * log10(stereo[i].mono / plain[i].mono), 0, accuracy: 1)
            XCTAssertEqual(lean < 0, [36, 37, 52, 53, 60, 61, 73, 74, 96, 97][i] % 2 == 0)
        }
        XCTAssertGreaterThan(abs(leans[0]), abs(leans[4]))
        XCTAssertGreaterThan(abs(leans[4]), abs(leans[8]))
    }

    func testElectricPianosGoByNumberAndName() {
        for program in 0..<128 {
            XCTAssertEqual(ElectricPiano.isGrand(preset("x", program), builtIn: true, generalMIDI: true), program == 2, "\(program)")
            XCTAssertEqual(ElectricPiano.isOther(preset("x", program), builtIn: true, generalMIDI: true), [4, 5].contains(program), "\(program)")
        }
        for name in ["Electric Grand", "Elec. Grand Piano", "CP-70", "CP70", "Yamaha CP-80", "CP80 Stage"] {
            XCTAssertTrue(ElectricPiano.isGrand(preset(name, 40), builtIn: false, generalMIDI: false), name)
            XCTAssertFalse(HighStrings.isAcousticPiano(preset(name, 0), builtIn: false, generalMIDI: true), name)
        }
        for name in ["Rhodes", "Rhodes Mk II", "Wurlitzer 200A", "E. Piano 1", "EP 2", "Electric Piano", "DX7 Electric Piano", "FM Piano"] {
            XCTAssertTrue(ElectricPiano.isOther(preset(name, 40), builtIn: false, generalMIDI: false), name)
            XCTAssertFalse(ElectricPiano.isGrand(preset(name, 40), builtIn: false, generalMIDI: false), name)
        }
        for name in ["Grand Piano", "Upright Piano", "Electric Guitar", "Electric Bass", "Rhodes & Strings", "Yamaha CS-80", "Clavinet", "Grand Harp"] {
            XCTAssertFalse(ElectricPiano.isGrand(preset(name, 4), builtIn: false, generalMIDI: true), name)
            XCTAssertFalse(ElectricPiano.isOther(preset(name, 4), builtIn: false, generalMIDI: true), name)
        }
    }

    // Silently: the sides move, left + right (mono) stays exactly the same, and off is the old sound.
    func testStereoVibratoOnlyMovesTheSides() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 128))
        func render(_ motion: StereoVibrato.Motion?) throws -> (left: [Float], right: [Float]) {
            let engine = AVAudioEngine(), sampler = AVAudioUnitSampler()
            engine.attach(sampler)
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 128)
            engine.connect(sampler, to: engine.mainMixerNode, format: format)
            try engine.start()
            try sampler.loadSoundBankInstrument(at: PianoEngine.appleGM, program: 4, bankMSB: 0x79, bankLSB: 0)
            let mover = StereoVibrato([sampler])
            mover.set(motion)
            var left: [Float] = [], right: [Float] = []
            for block in 0..<690 {   // 2 seconds; off again after 1.5
                if block == 0 { sampler.startNote(60, withVelocity: 100, onChannel: 0) }
                if block == 200 { sampler.startNote(67, withVelocity: 100, onChannel: 0) }
                if block == 517 { mover.set(nil) }
                _ = try engine.renderOffline(128, to: buffer)
                let data = try XCTUnwrap(buffer.floatChannelData)
                left += UnsafeBufferPointer(start: data[0], count: 128)
                right += UnsafeBufferPointer(start: data[1], count: 128)
            }
            return (left, right)
        }
        let plain = try render(nil)
        for (motion, sides) in [(StereoVibrato.Motion.suitcase, 6.3), (.grand, 3.0)] {
        let moved = try render(motion)
        var most = 0.0, least = 0.0
        for start in stride(from: 4410, to: 60000, by: 882) {
            let l = moved.left[start..<start + 882].reduce(0) { $0 + Double($1 * $1) }, r = moved.right[start..<start + 882].reduce(0) { $0 + Double($1 * $1) }
            most = max(most, 10 * log10(r / l)); least = min(least, 10 * log10(r / l))
        }
        XCTAssertEqual(most, sides, accuracy: 0.8)
        XCTAssertEqual(least, -sides, accuracy: 0.8)
        for i in plain.left.indices {
            guard abs(moved.left[i] + moved.right[i] - plain.left[i] - plain.right[i]) < 0.0001 else { return XCTFail("mono changed at \(i)") }
            if i > 517 * 128 + 2300, abs(moved.left[i] - plain.left[i]) > 0.0001 { return XCTFail("still moving at \(i)") }
        }
        }
    }

    func testSectionsGoByNumberAndName() {
        for program in 0..<128 {
            let section = SectionStereo.of(preset("x", program), builtIn: true, generalMIDI: true)
            let expected = (8...15).contains(program) || [44, 45, 48, 49, 50, 51, 61, 62, 63].contains(program)
            XCTAssertEqual(section != nil, expected, "\(program)")
        }
        func named(_ name: String, _ program: Int = 90) -> SectionStereo? { SectionStereo.of(preset(name, program), builtIn: false, generalMIDI: true) }
        for name in ["Strings", "Slow Strings", "Ensemble Strings", "String Ensemble 1", "Violins", "Cello Section", "Synth Strings", "Tremolo Strings", "Pizzicato Strings"] {
            XCTAssertEqual(named(name), .strings, name)
        }
        for name in ["Brass", "Brass Section", "Big Band Brass", "Synth Brass 2", "Trumpet Section", "Trombones"] { XCTAssertEqual(named(name), .brass, name) }
        for name in ["Vibes", "Vibraphone", "Marimba", "Xylophone", "Glockenspiel", "Celesta", "Music Box", "Tubular Bells", "Dulcimer"] {
            guard case .mallets? = named(name) else { XCTFail(name); continue }
        }
        for name in ["Violin", "Viola", "Cello", "Contrabass", "Solo Strings", "Harp", "Trumpet", "Trombone", "Tuba", "French Horn", "Muted Trumpet", "Kalimba", "Steel Drums", "Bells",
                     "Nylon String Guitar", "12 String", "Steel Strings", "String Bass", "Piano & Strings", "Strings & Brass", "Choir Pad", "Brass & Sax"] {
            XCTAssertNil(named(name), name)
        }
        XCTAssertNotNil(named("Bells", 14))
    }

    func testSectionSeats() {
        let strings = (0...127).map(SectionStereo.strings.pan), piano = SectionStereo.mallets(48...96)
        // From the basses' lowest B (right) to the violins' highest A (left), always moving the same way.
        XCTAssertEqual(strings[23], 50); XCTAssertEqual(strings[105], -50); XCTAssertEqual(strings[0], 50); XCTAssertEqual(strings[127], -50)
        for note in 23..<105 {
            let step = strings[note] - strings[note + 1]
            XCTAssertGreaterThan(step, 0, "\(note)"); XCTAssertLessThan(step, 2, "\(note)")
        }
        XCTAssertGreaterThan(strings[43], 30); XCTAssertLessThan(strings[84], -30)            // still wide where most notes are
        XCTAssertEqual(piano.pan(48), -40); XCTAssertEqual(piano.pan(96), 40); XCTAssertEqual(piano.pan(20), -40)
    }

    private func orders(_ notes: [Int]) -> [[Int]] {
        return notes.count < 2 ? [notes] : notes.flatMap { n in orders(notes.filter { $0 != n }).map { [n] + $0 } }
    }

    func testBrassFillsFourSeats() {
        XCTAssertEqual((0..<4).map { BrassSeats.pan($0).rounded() }, [-25, -8, 8, 25])
        let chords = [[0, 4, 7, 10], [0, 1, 2, 3], [0, 3, 7, 14], [4, 9, 10, 14], [0, 4, 7, 11], [0, 7, 10, 16], [0, 3, 6, 9], [8, 9, 10, 11]]
        for chord in chords { for root in 48..<60 { for order in orders(chord.map { $0 + root }) {
            var b = BrassSeats()
            XCTAssertEqual(Set(order.map { b.start($0, now: 0) }).count, 4, "\(order)")
        } } }
        // Five to eight notes: every seat is used, an octave shares its seat, and no seat has more than two different note names.
        for chord in [[48, 52, 58, 62, 69], [48, 55, 58, 62, 64, 69], [46, 53, 56, 60, 62, 67, 72], [48, 52, 55, 58, 60, 62, 64, 69], [41, 48, 51, 55, 58, 62, 67, 69]] {
            for shift in 0..<12 { for turn in chord.indices {
                var b = BrassSeats(), names: [Int: Int] = [:]
                for p in Array(chord[turn...] + chord[..<turn]).map({ $0 + shift }) {
                    let seat = b.start(p, now: 0)
                    XCTAssertEqual(names[p % 12] ?? seat, seat); names[p % 12] = seat
                }
                XCTAssertEqual(Set(names.values).count, 4)
                XCTAssertLessThanOrEqual(Dictionary(grouping: names.values) { $0 }.values.map { $0.count }.max() ?? 9, 2)
            } }
        }
    }

    func testBrassSeatsStay() {
        // The same chord again, its keys in another order: everybody sits where they sat. Long after that the order counts again.
        var b = BrassSeats()
        let chord = [57, 59, 60, 64]
        let first = chord.map { b.start($0, now: 0) }
        chord.forEach { b.stop($0, pedalDown: false, now: 0.2) }
        XCTAssertEqual(chord.reversed().map { b.start($0, now: 0.4) }, first.reversed())
        // A fast repeat of one note in the chord.
        for k in 0..<50 { b.stop(60, pedalDown: false, now: 0.5 + Double(k) * 0.05); XCTAssertEqual(b.start(60, now: 0.52 + Double(k) * 0.05), first[2]) }
        // The pedal keeps notes in their seats, also while they are repeated; without it the seats are free.
        b.clear()
        let held = chord.map { b.start($0, now: 10) }
        chord.forEach { b.stop($0, pedalDown: true, now: 10.1) }
        XCTAssertEqual(b.start(60, now: 20), held[2]); b.stop(60, pedalDown: true, now: 20)
        let extra = b.start(65, now: 20)                                                      // all taken: shares
        XCTAssertTrue(held.contains(extra))
        XCTAssertNotEqual(b.start(67, now: 20), extra)                                        // the next one joins another seat
        b.pedalUp()
        b.stop(65, pedalDown: false, now: 20); b.stop(67, pedalDown: false, now: 20)
        XCTAssertEqual(b.start(57, now: 30), BrassSeats.usual(57))
        // A line on its own sits in its usual seats, and neighbors are at most one seat apart.
        b.clear()
        for p in 40..<90 { XCTAssertEqual(b.start(p, now: 0), BrassSeats.usual(p)); b.stop(p, pedalDown: false, now: 0); XCTAssertLessThanOrEqual(abs(BrassSeats.usual(p) - BrassSeats.usual(p + 1)), 1) }
        // Two keys on the same pitch: it sounds until both are up. Letting go of an unknown note does nothing.
        b.clear(); _ = b.start(60, now: 0); _ = b.start(60, now: 0)
        b.stop(60, pedalDown: false, now: 0); b.stop(99, pedalDown: false, now: 0)
        XCTAssertNotEqual(b.start(61, now: 9), BrassSeats.usual(60))
    }
}
