import Foundation

// Apple's pianos are recorded in mono. Low notes lean left and high notes lean right, as for somebody sitting at the piano.
// The sampler does it itself: one more connection in the instrument, from the key to the pan position, so there is no effect
// behind it and no delay. Pianos that already are stereo stay as they are.
enum PianoStereo {
    // 0 = mono, 1 = the ends hard left and right. At 0.3 the two sides differ by about 6 dB at the ends of a piano, and all
    // notes keep their loudness: in mono the highest key loses less than 1 dB.
    static let width = 0.3
    private static let key = 300, pan = 1344274432   // the sampler's own numbers

    static func spread(_ layers: inout [[String: Any]]) -> Bool {
        func isPanned(_ part: [String: Any]) -> Bool { return abs(part["pan"] as? Double ?? 0) > 0.001 }
        let stereo = layers.contains { isPanned($0) || ($0["Zones"] as? [[String: Any]] ?? []).contains(where: isPanned) }
        if layers.isEmpty || stereo { return false }
        for l in layers.indices {
            guard var connections = layers[l]["Connections"] as? [[String: Any]] else { return false }
            let id = 1 + (connections.compactMap { $0["ID"] as? Int }.max() ?? 0)
            connections.append(["ID": id, "source": key, "destination": pan, "scale": width, "bipolar": 1, "transform": 1, "control": 0, "inverse": 0, "enabled": 1])
            layers[l]["Connections"] = connections
        }
        return true
    }
}

// What acoustic pianos get: both, unless Settings > Flags disables them.
struct PianoOptions: Equatable {
    var stereo: Bool
    var ring: Bool

    static var current: PianoOptions {
        return PianoOptions(stereo: !ExperimentalFlags.shared.isOn(.monoPianos), ring: !ExperimentalFlags.shared.isOn(.dampHighStrings))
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
