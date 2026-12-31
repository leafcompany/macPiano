import Foundation

// Stereo by place: every key has its own fixed position, so a note never waits for the rest of a chord.
enum KeyPlaces {
    // One zone for every key instead of one for a group of keys. pan: percent, minus = left.
    static func spread(_ layers: inout [[String: Any]], _ pan: (Int) -> Double) -> Bool {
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
}

// Mallets, string sections and brass sections. Apple's sounds go by number, soundfonts by name, or by number if the name says
// nothing and the file follows the General MIDI list. Solo instruments stay in the middle.
enum SectionStereo: Equatable {
    case mallets(ClosedRange<Int>)   // the keys of the instrument, as they are written in music
    case strings
    case brass

    func pan(_ key: Int) -> Double {
        switch self {
        case .mallets(let keys):
            // As the player sees it: low left, high right, about as wide as the piano (6 dB at the ends).
            let place = Double(min(max(key, keys.lowerBound), keys.upperBound) - keys.lowerBound) / Double(keys.count - 1)
            return 40 * (2 * place - 1)
        case .strings:
            // A string orchestra seen from the audience: first violins left, second violins, violas, cellos right. The basses
            // stand behind the cellos, a little nearer to the middle. 8 dB between the sides on the left, 6 on the right.
            let points = [(28, 28.0), (43, 40.0), (60, 0.0), (84, -50.0)]
            guard let next = points.firstIndex(where: { key < $0.0 }) else { return -50 }
            if next == 0 { return points[0].1 }
            let a = points[next - 1], b = points[next]
            return a.1 + (b.1 - a.1) * Double(key - a.0) / Double(b.0 - a.0)
        case .brass:
            // A big band seen from the audience: 2, 1, 3, 4, trumpets behind trombones. The trombones often play the trumpets'
            // notes an octave lower, so octaves share a seat. The tones of a chord spread over the seats (this order was the
            // best of all smooth ones for common chords in every key); at most 3.5 dB.
            let seats = [-1, -1, 1, 3, 3, 3, 1, -1, -3, -3, -3, -3]
            return 25 * Double(seats[key % 12]) / 3
        }
    }

    static func of(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> SectionStereo? {
        if preset.msb == 0x78 { return nil }
        let number = preset.msb == 0x79 ? byNumber(preset.program) : nil
        if builtIn { return number }
        if let named = byName(preset.name) { return named }
        guard generalMIDI, let section = number else { return nil }
        if AutomaticBend.sound(name: preset.name) == nil { return section }
        // "Bells" alone can be anything, with the number of the tubular bells it is them.
        return Set(AutomaticBend.split(preset.name)).isSubset(of: ["bell", "mallet"]) && (8...15).contains(preset.program) ? section : nil
    }

    private static func byNumber(_ program: Int) -> SectionStereo? {
        switch program {
        case 8: return .mallets(48...96)     // celesta
        case 9: return .mallets(55...84)     // glockenspiel
        case 10: return .mallets(48...96)    // music box
        case 11: return .mallets(53...89)    // vibraphone
        case 12: return .mallets(45...96)    // marimba
        case 13: return .mallets(53...96)    // xylophone
        case 14: return .mallets(60...77)    // tubular bells
        case 15: return .mallets(50...86)    // dulcimer
        case 44, 45, 48...51: return .strings   // tremolo and pizzicato strings are whole sections too
        case 61...63: return .brass
        default: return nil
        }
    }

    private static let malletWords: [(word: String, program: Int)] = [("celesta", 8), ("celeste", 8), ("glockenspiel", 9), ("glock", 9), ("vibraphone", 11), ("vibe", 11),
                                                                      ("marimba", 12), ("xylophone", 13), ("dulcimer", 15)]
    private static let group: Set<String> = ["section", "sect", "sec", "ensemble", "ens", "orchestra", "orch"]
    // Mixed sounds and other instruments.
    private static let other: Set<String> = ["solo", "piano", "ep", "rhode", "organ", "choir", "voice", "vox", "pad", "lead", "hit", "guitar", "gtr", "bass", "bs", "harp", "flute", "sax",
                                             "oboe", "woodwind", "wind", "drum", "kit", "key", "clav", "nylon", "steel", "12", "french", "fx"]

    private static func byName(_ name: String) -> SectionStereo? {
        let words = AutomaticBend.split(name), all = Set(words), text = name.lowercased()
        if !all.isDisjoint(with: other) { return nil }
        let mallets = malletWords.first { all.contains($0.word) }?.program ?? (all.isSuperset(of: ["tubular", "bell"]) ? 14 : (all.isSuperset(of: ["music", "box"]) ? 10 : nil))
        // split() makes "strings" and "string" the same, but a single violin isn't a section.
        let strings = ["strings", "violins", "violas", "cellos", "celli"].contains(where: text.contains)
            || (!all.isDisjoint(with: ["string", "violin", "viola", "cello"]) && !all.isDisjoint(with: group))
        let brass = all.contains("brass") || ["trumpets", "trombones"].contains(where: text.contains)
            || (!all.isDisjoint(with: ["trumpet", "trombone", "horn"]) && !all.isDisjoint(with: group))
        switch (mallets, strings, brass) {
        case (let program?, false, false): return byNumber(program)
        case (nil, true, false): return .strings
        case (nil, false, true): return .brass
        default: return nil
        }
    }
}
