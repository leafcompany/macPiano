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
        let new = HighStrings.soften(["Instrument": ["Layers": [layer(0.99), layer(5)], "Banks": ["a": [7, 8, 7, 9]]]])
        XCTAssertEqual(releases(new), [[20, HighStrings.release, 0.1], [20, 5, 0.1]])
        XCTAssertEqual((new?["Instrument"] as? [String: Any])?["Banks"] as? [String: [Int]], ["a": [7, 8]])   // each needed sample once
        XCTAssertNil(HighStrings.soften(["Instrument": ["Layers": [layer(5)], "Banks": ["a": [7]]]]))
        XCTAssertNil(HighStrings.soften([:]))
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
            if i == 1 { sampler.auAudioUnit.fullState = try XCTUnwrap(sampler.auAudioUnit.fullState.flatMap(HighStrings.soften)) }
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
}
