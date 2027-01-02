import AVFoundation
import XCTest
@testable import macPiano

// Tests press real keys, so macPiano must stay silent while they run, and out of the way.
final class SilentTests: XCTestCase {
    @MainActor func testNothingIsOnTheScreen() {
        XCTAssertEqual(NSApp.activationPolicy(), .prohibited)
        XCTAssertFalse(NSApp.isActive)
        XCTAssertEqual(NSApp.windows.filter { $0.isVisible && $0.alphaValue > 0 && $0.screen != nil }.map(\.title), [])
    }

    @MainActor func testNothingReachesTheSpeakers() throws {
        continueAfterFailure = false
        XCTAssertTrue(PianoEngine.isSilent)                            // decided by the app's own engine, at its launch
        let piano = PianoEngine()
        XCTAssertEqual(piano.engine.mainMixerNode.outputVolume, 0)
        piano.setVolume(1)
        XCTAssertEqual(piano.engine.mainMixerNode.outputVolume, 0)     // the Volume slider can't bring it back
        XCTAssertEqual(piano.volume, 1)
        try XCTSkipUnless(piano.engine.isRunning, "this Mac has no sound output")

        // The notes are really played, and the output is exactly zero.
        final class Peak: @unchecked Sendable { var played: Float = 0, output: Float = 0, buffers = 0 }
        let peak = Peak()
        func loudest(_ buffer: AVAudioPCMBuffer) -> Float {
            guard let data = buffer.floatChannelData else { return 0 }
            return (0..<Int(buffer.format.channelCount)).flatMap { c in (0..<Int(buffer.frameLength)).map { abs(data[c][$0]) } }.max() ?? 0
        }
        let mixer = piano.engine.mainMixerNode
        for sampler in piano.samplers { sampler.installTap(onBus: 0, bufferSize: 4096, format: nil) { b, _ in peak.played = max(peak.played, loudest(b)) } }
        mixer.installTap(onBus: 0, bufferSize: 4096, format: nil) { b, _ in peak.output = max(peak.output, loudest(b)); peak.buffers += 1 }
        defer { piano.samplers.forEach { $0.removeTap(onBus: 0) }; mixer.removeTap(onBus: 0); piano.panic() }
        let end = Date().addingTimeInterval(5)
        while (peak.played < 0.001 || peak.buffers < 4) && Date() < end {        // the sound may still be loading
            piano.noteOn(60)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            piano.noteOff(60)
        }
        XCTAssertGreaterThan(peak.played, 0.001)
        XCTAssertGreaterThan(peak.buffers, 0)
        XCTAssertEqual(peak.output, 0)
    }
}
