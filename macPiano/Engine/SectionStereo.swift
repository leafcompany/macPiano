import Foundation

// Stereo by place: every key has its own fixed position, so a note never waits for the rest of a chord.
enum KeyPlaces {
    // The whole instrument at one place.
    static func put(_ layers: inout [[String: Any]], at pan: Double) -> Bool {
        if layers.isEmpty || PianoStereo.isStereo(layers) { return false }
        for l in layers.indices {
            guard var zones = layers[l]["Zones"] as? [[String: Any]] else { return false }
            for z in zones.indices { zones[z]["pan"] = pan }
            layers[l]["Zones"] = zones
        }
        return true
    }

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

// A big band seen from the audience: four seats, 2 1 3 4 from left to right, trumpets behind trombones. Every note gets its
// seat when it starts and keeps it, so it never waits for the rest of a chord:
//   - the seat of the same note name in another octave, if that sounds (trumpet 1 and trombone 1),
//   - else its usual seat if that is free, or the nearest free one. So four different notes fill the four seats.
//   - With all four taken it joins the one with the fewest notes.
// Notes that only the pedal keeps count too. A chord played again soon sits like before, whatever the order of its keys.
struct BrassSeats {
    static let count = 4
    static let memory = 1.5                       // seconds
    static func pan(_ seat: Int) -> Double { return 25 * Double(2 * seat - 3) / 3 }   // percent; 3.5 dB at the outer seats

    // By note name. A line on its own walks over the seats without leaps.
    static func usual(_ pitch: Int) -> Int { return [1, 1, 2, 3, 3, 3, 2, 1, 0, 0, 0, 0][pitch % 12] }

    private var notes: [Int: (seat: Int, keys: Int)] = [:]   // what sounds; no keys = only the pedal keeps it
    private var last: [Int: (seat: Int, time: TimeInterval)] = [:]   // by note name

    mutating func start(_ pitch: Int, now: TimeInterval) -> Int {
        let name = pitch % 12
        let seat = notes.first { $0.key % 12 == name }?.value.seat ?? free(pitch, now: now)
        notes[pitch] = (seat, (notes[pitch]?.keys ?? 0) + 1)
        last[name] = (seat, now)
        return seat
    }

    private func free(_ pitch: Int, now: TimeInterval) -> Int {
        var wish = BrassSeats.usual(pitch)
        if let l = last[pitch % 12], now - l.time < BrassSeats.memory { wish = l.seat }
        let taken = (0..<BrassSeats.count).map { seat in notes.values.filter { $0.seat == seat }.count }
        // Fewest notes first (a free seat has none), then the nearest, then the one further inside.
        func order(_ s: Int) -> (Int, Int, Int) { return (taken[s], abs(s - wish), abs(2 * s - 3)) }
        return (0..<BrassSeats.count).min { order($0) < order($1) } ?? wish
    }

    mutating func stop(_ pitch: Int, pedalDown: Bool, now: TimeInterval) {
        guard let note = notes[pitch], note.keys > 0 else { return }
        last[pitch % 12] = (note.seat, now)
        notes[pitch] = note.keys > 1 || pedalDown ? (note.seat, note.keys - 1) : nil
    }

    mutating func pedalUp() { notes = notes.filter { $0.value.keys > 0 } }
    mutating func clear() { self = BrassSeats() }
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
            // A string orchestra seen from the audience: violins left, violas and cellos right, basses outermost right. It runs
            // from the lowest string of a five-string bass (B, MIDI 23) to the highest A of a violin (MIDI 105), 8 dB between
            // the sides at both ends. The curve moves faster in the middle, where most notes are played.
            let place = min(max((Double(key) - 23) / (105 - 23), 0), 1)
            return 50 * cos(.pi * place)
        case .brass: return BrassSeats.pan(BrassSeats.usual(key))   // the engine chooses the seat when a note starts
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
