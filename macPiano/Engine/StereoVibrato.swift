import AVFoundation

// The sound moves slowly from side to side: a little on the Electric Grand (the CP-70 has a stereo output and a tremolo), more
// on the other electric pianos, like a suitcase Rhodes. That one is a test, off by default (Settings > Flags).
// It works on the finished sound of each sampler, right after it is made, so there is no extra node and no delay. All
// samplers follow the same clock: one movement for all notes, which also goes on between them.
final class StereoVibrato {
    struct Motion: Equatable {
        var rate: Double   // times per second
        var depth: Float   // 0 = still, 1 = fully left and right
        static let grand = Motion(rate: 2, depth: 0.17)        // up to 3 dB between the sides
        static let suitcase = Motion(rate: 4.5, depth: 0.35)   // up to 6 dB
    }
    static let fade = 0.05   // seconds for switching on and off without a click

    // Read and written by the audio thread; the app only writes `target` and `rate`.
    private struct State {
        var target: Float = 0
        var now: Float = 0
        var rate = 1.0
        var sampleRate = 44100.0
    }
    private let samplers: [AVAudioUnitSampler]
    private var states: [UnsafeMutablePointer<State>] = []
    private(set) var motion: Motion?   // nil = still

    init(_ samplers: [AVAudioUnitSampler]) { self.samplers = samplers }

    deinit {
        for (sampler, state) in zip(samplers, states) {
            AudioUnitRemoveRenderNotify(sampler.audioUnit, StereoVibrato.move, state)
            state.deallocate()
        }
    }

    func set(_ new: Motion?) {
        guard new != motion else { return }
        motion = new
        if states.isEmpty {   // nothing at all is added before the first use
            for sampler in samplers {
                let state = UnsafeMutablePointer<State>.allocate(capacity: 1)
                state.initialize(to: State())
                state.pointee.sampleRate = sampler.outputFormat(forBus: 0).sampleRate
                states.append(state)
                AudioUnitAddRenderNotify(sampler.audioUnit, StereoVibrato.move, state)
            }
        }
        for state in states {
            if let new = new { state.pointee.rate = new.rate }   // still fades out at the old speed
            state.pointee.target = new?.depth ?? 0
        }
    }

    // What one side gets the other side loses, so left + right (mono) never changes.
    private static let move: AURenderCallback = { context, flags, time, _, frames, data in
        let state = context.assumingMemoryBound(to: State.self)
        guard flags.pointee.contains(.unitRenderAction_PostRender), !flags.pointee.contains(.unitRenderAction_PostRenderError) else { return noErr }
        let target = state.pointee.target
        var depth = state.pointee.now
        if target == 0 && depth == 0 { return noErr }
        guard let data = data else { return noErr }
        let step = Motion.suitcase.depth / Float(StereoVibrato.fade * state.pointee.sampleRate)
        let buffers = UnsafeMutableAudioBufferListPointer(data)
        if flags.pointee.contains(.unitRenderAction_OutputIsSilence) || buffers.count != 2 {
            let far = step * Float(frames)
            state.pointee.now = depth < target ? min(target, depth + far) : max(target, depth - far)
            return noErr
        }
        guard let left = buffers[0].mData?.assumingMemoryBound(to: Float.self), let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
        let turn = 2 * Double.pi * state.pointee.rate / state.pointee.sampleRate
        let start = (time.pointee.mSampleTime * state.pointee.rate / state.pointee.sampleRate).truncatingRemainder(dividingBy: 1) * 2 * Double.pi
        var s = sin(start), c = cos(start)
        let ds = sin(turn), dc = cos(turn)
        for i in 0..<Int(frames) {
            depth = depth < target ? min(target, depth + step) : max(target, depth - step)
            let side = (left[i] + right[i]) / 2 * depth * Float(s)
            left[i] -= side
            right[i] += side
            (s, c) = (s * dc + c * ds, c * dc - s * ds)
        }
        state.pointee.now = depth
        return noErr
    }
}

// Electric pianos. Apple's sounds go by number, soundfonts by name, or by number if the file follows the General MIDI list.
enum ElectricPiano {
    private static let not: Set<String> = ["bass", "string", "pad", "choir", "voice", "organ", "bell", "guitar", "kit", "drum", "harpsichord", "toy", "harp", "cs"]
    private static let electric: Set<String> = ["electric", "elec", "el", "e"]

    // With strings and pickups, like the Yamaha CP-70 and CP-80.
    static func isGrand(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Bool {
        return check(preset, builtIn, generalMIDI, programs: [2]) { words in
            let set = Set(words)
            return (set.contains("grand") && !set.isDisjoint(with: electric)) || zip(words, words.dropFirst()).contains { $0 == "cp" && ["70", "80"].contains($1) }
        }
    }

    // Rhodes, Wurlitzer, FM...
    static func isOther(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Bool {
        if isGrand(preset, builtIn: builtIn, generalMIDI: generalMIDI) { return false }
        return check(preset, builtIn, generalMIDI, programs: [4, 5]) { words in
            let set = Set(words)
            return !set.isDisjoint(with: ["ep", "epiano", "rhode", "rhodes", "wurli", "wurlitzer", "wurly"])
                || (set.contains("piano") && (!set.isDisjoint(with: electric) || !set.isDisjoint(with: ["fm", "dx", "tine"])))
        }
    }

    private static func check(_ preset: Preset, _ builtIn: Bool, _ generalMIDI: Bool, programs: Set<Int>, _ named: ([String]) -> Bool) -> Bool {
        if preset.msb == 0x78 { return false }
        let number = preset.msb == 0x79 && programs.contains(preset.program)
        if builtIn { return number }
        let words = AutomaticBend.split(preset.name)
        if !Set(words).isDisjoint(with: not) { return false }
        return named(words) || (generalMIDI && number && AutomaticBend.sound(name: preset.name) == nil)
    }
}
