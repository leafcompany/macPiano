import Foundation

// Apple's pianos are recorded in mono. Low notes lean left and high notes lean right, as for somebody sitting at the piano.
// The sampler does it itself: one more connection in the instrument, from the key to the pan position, so there is no effect
// behind it and no delay. Pianos that already are stereo stay as they are.
enum PianoStereo {
    // 0 = mono, 1 = the ends hard left and right. At 0.3 the two sides differ by about 6 dB at the ends of a piano, and all
    // notes keep their loudness: in mono the highest key loses less than 1 dB.
    static let width = 0.3
    private static let key = 300, pan = 1344274432   // the sampler's own numbers

    static func isStereo(_ layers: [[String: Any]]) -> Bool {
        func isPanned(_ part: [String: Any]) -> Bool { return abs(part["pan"] as? Double ?? 0) > 0.001 }
        return layers.contains { isPanned($0) || ($0["Zones"] as? [[String: Any]] ?? []).contains(where: isPanned) }
    }

    static func spread(_ layers: inout [[String: Any]]) -> Bool {
        if layers.isEmpty || isStereo(layers) { return false }
        for l in layers.indices {
            guard var connections = layers[l]["Connections"] as? [[String: Any]] else { return false }
            let id = 1 + (connections.compactMap { $0["ID"] as? Int }.max() ?? 0)
            connections.append(["ID": id, "source": key, "destination": pan, "scale": width, "bipolar": 1, "transform": 1, "control": 0, "inverse": 0, "enabled": 1])
            layers[l]["Connections"] = connections
        }
        return true
    }
}

// The pipes of a church organ stand in two halves: C, D, E, F#, G#, A# on the left (the C side), the other six on the right
// (the C# side). The biggest pipes are at the outside and the smallest near the middle, so every key has its own place.
enum OrganStereo {
    // Sides in percent for the lowest and the highest key of an organ; low C differs by about 6 dB, middle C by 4.
    static let outside = 40.0, inside = 10.0
    private static let lowest = 36.0, highest = 96.0

    static func pan(_ key: Int) -> Double {
        let up = min(max((Double(key) - lowest) / (highest - lowest), 0), 1)
        return (outside + (inside - outside) * up) * (key % 2 == 0 ? -1 : 1)
    }

    // One zone for every key instead of one for a group of keys.
    static func spread(_ layers: inout [[String: Any]]) -> Bool {
        if layers.isEmpty || PianoStereo.isStereo(layers) { return false }
        for l in layers.indices {
            guard let zones = layers[l]["Zones"] as? [[String: Any]] else { return false }
            let low = layers[l]["min key"] as? Int ?? 0, high = layers[l]["max key"] as? Int ?? 127
            var new: [[String: Any]] = []
            for zone in zones {
                let first = max(low, zone["min key"] as? Int ?? 0), last = min(high, zone["max key"] as? Int ?? 127)
                guard first <= last else { continue }
                for key in first...last {
                    var one = zone
                    one["ID"] = new.count
                    one["min key"] = key
                    one["max key"] = key
                    one["pan"] = pan(key)
                    new.append(one)
                }
            }
            layers[l]["Zones"] = new
        }
        return true
    }

    // Apple's sounds go by number, soundfonts by name, or by number if the file follows the General MIDI list.
    static func isChurchOrgan(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Bool {
        if preset.msb == 0x78 { return false }
        let number = preset.msb == 0x79 && preset.program == 19
        if builtIn { return number }
        let words = Set(AutomaticBend.split(preset.name))
        if words.contains("organ"), !words.isDisjoint(with: ["church", "pipe", "cathedral", "chapel"]) { return true }
        if words.contains("pan") { return false }   // pan pipes
        return generalMIDI && number && AutomaticBend.sound(name: preset.name) == nil
    }
}

// What a sound gets on top of its samples, unless Settings > Flags disables it.
struct SoundExtras: Equatable {
    enum Kind { case piano, electricGrand, electricPiano, churchOrgan }
    var kind: Kind
    var stereo: Bool
    var ring: Bool

    static func of(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> SoundExtras? {
        let kind: Kind
        if HighStrings.isAcousticPiano(preset, builtIn: builtIn, generalMIDI: generalMIDI) {
            kind = .piano
        } else if ElectricPiano.isGrand(preset, builtIn: builtIn, generalMIDI: generalMIDI) {
            kind = .electricGrand
        } else if ElectricPiano.isOther(preset, builtIn: builtIn, generalMIDI: generalMIDI) {
            kind = .electricPiano
        } else if OrganStereo.isChurchOrgan(preset, builtIn: builtIn, generalMIDI: generalMIDI) {
            kind = .churchOrgan
        } else {
            return nil
        }
        return SoundExtras(kind: kind, stereo: true, ring: true).updated
    }

    // With the flags of this moment.
    var updated: SoundExtras {
        return SoundExtras(kind: kind, stereo: (kind == .piano || kind == .churchOrgan) && !ExperimentalFlags.shared.isOn(.monoPianos),
                           ring: (kind == .piano || kind == .electricGrand) && !ExperimentalFlags.shared.isOn(.dampHighStrings))
    }

    var isElectric: Bool { return kind == .electricGrand || kind == .electricPiano }

    // From side to side, with the flags of this moment. It needs no loading.
    var motion: StereoVibrato.Motion? {
        if ExperimentalFlags.shared.isOn(.monoPianos) { return nil }
        if kind == .electricGrand { return .grand }
        return kind == .electricPiano && !ExperimentalFlags.shared.isOn(.stillElectricPianos) ? .suitcase : nil
    }

    func spread(_ layers: inout [[String: Any]]) -> Bool {
        guard stereo else { return false }
        return kind == .churchOrgan ? OrganStereo.spread(&layers) : PianoStereo.spread(&layers)
    }
}

// Changes the layers of an instrument in the saved state of a sampler; nil = nothing to change (or not readable).
enum SamplerState {
    static func edit(_ state: [String: Any], _ change: (inout [[String: Any]]) -> Bool) -> [String: Any]? {
        guard var instrument = state["Instrument"] as? [String: Any], var layers = instrument["Layers"] as? [[String: Any]],
              let banks = instrument["Banks"] as? [String: [Int]], change(&layers) else { return nil }
        instrument["Layers"] = layers
        // The sampler adds this list of samples to the one it has, so sending all of it back would double it with every change
        // (a million entries after nine). Each needed sample once is enough.
        let used = Set(layers.flatMap { ($0["Zones"] as? [[String: Any]] ?? []).compactMap { $0["waveform"] as? Int } })
        instrument["Banks"] = banks.mapValues { used.intersection($0).sorted() }
        var new = state
        new["Instrument"] = instrument
        return new
    }
}
