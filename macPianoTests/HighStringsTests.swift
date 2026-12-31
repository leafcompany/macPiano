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
            if stereo { sampler.auAudioUnit.fullState = try XCTUnwrap(sampler.auAudioUnit.fullState.flatMap { SamplerState.edit($0, OrganStereo.spread) }) }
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
}
