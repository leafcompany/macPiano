import XCTest
@testable import macPiano

final class AudioLatencyTests: XCTestCase {
    func testBufferSize() {
        XCTAssertEqual(AudioLatency.frames(sampleRate: 44100, minimum: 14, maximum: 4096), 128)
        XCTAssertEqual(AudioLatency.frames(sampleRate: 48000, minimum: 14, maximum: 4096), 128)
        XCTAssertEqual(AudioLatency.frames(sampleRate: 96000, minimum: 14, maximum: 4096), 256)
        XCTAssertEqual(AudioLatency.frames(sampleRate: 192000, minimum: 14, maximum: 4096), 512)
    }

    func testBufferSizeStaysInsideTheDeviceRange() {
        XCTAssertEqual(AudioLatency.frames(sampleRate: 48000, minimum: 480, maximum: 4096), 480)
        XCTAssertEqual(AudioLatency.frames(sampleRate: 48000, minimum: 14, maximum: 64), 64)
    }
}
