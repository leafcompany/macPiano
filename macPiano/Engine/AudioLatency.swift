import CoreAudio

// A smaller audio buffer = less delay between a key and its sound (measured on the MacBook Air speakers: 512 frames
// 20.8 ms, 256 11.6 ms, 128 7.1 ms from the note call to the first sounding frame). The size is a request of THIS
// process: other apps keep their own, and it is gone when macPiano quits.
enum AudioLatency {
    // 128 frames at 44.1 / 48 kHz, the same time at higher rates, kept inside what the device allows.
    static func frames(sampleRate: Double, minimum: Double, maximum: Double) -> UInt32 {
        let wanted: Double = sampleRate > 100_000 ? 512 : (sampleRate > 50_000 ? 256 : 128)
        return UInt32(max(minimum, min(maximum, wanted)))
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        return AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var addr = address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func bufferFrames(_ device: AudioObjectID) -> UInt32? {
        return read(device, kAudioDevicePropertyBufferFrameSize, UInt32(0))
    }

    @discardableResult
    static func setBufferFrames(_ device: AudioObjectID, _ frames: UInt32) -> Bool {
        var addr = address(kAudioDevicePropertyBufferFrameSize)
        var value = frames
        return AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    // Asks for the small buffer. Returns the size to go back to if the engine then fails to start; nil = nothing changed.
    static func lower(_ device: AudioObjectID) -> UInt32? {
        guard let current = bufferFrames(device),
              let rate = read(device, kAudioDevicePropertyNominalSampleRate, Double(0)),
              let range = read(device, kAudioDevicePropertyBufferFrameSizeRange, AudioValueRange()) else { return nil }
        let wanted = frames(sampleRate: rate, minimum: range.mMinimum, maximum: range.mMaximum)
        if current <= wanted { return nil }
        return setBufferFrames(device, wanted) ? current : nil
    }
}
