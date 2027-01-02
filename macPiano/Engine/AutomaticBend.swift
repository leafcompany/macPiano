import Foundation

// Bend style > Automatic: which bend each instrument gets. Liz's choices; change them here, nowhere else.
// Keyboards and synths: linear. Fretted strings and classical winds: String Bend. Strings without frets, jazz winds and
// voices: Natural Bend.
enum AutomaticBend {
    enum Pick: Equatable {
        case linear, string, natural
        var style: GuitarStyle? { self == .linear ? nil : (self == .string ? .rock : .slide) }
    }

    // fades: a held bend slowly loses level, as a plucked or struck string does. Sounds that can hold a note (winds, voices,
    // bowed strings, organs, synths) never do. It depends on the instrument only, not on how the style was chosen.
    struct Sound: Equatable { let pick: Pick; let fades: Bool }

    // Apple's sounds and General MIDI soundfonts, programs counted from 0.
    static let programs: [(range: ClosedRange<Int>, pick: Pick, fades: Bool, what: String)] = [
        (0...15, .linear, true, "pianos, mallets, bells"),
        (16...21, .linear, false, "organs, accordion"),
        (22...22, .natural, false, "harmonica"),
        (23...23, .linear, false, "tango accordion"),
        (24...31, .string, true, "guitars"),
        (32...32, .natural, true, "acoustic (upright) bass"),
        (33...34, .string, true, "fingered and picked bass"),
        (35...35, .natural, true, "fretless bass"),
        (36...37, .string, true, "slap bass"),
        (38...39, .linear, false, "synth bass"),
        (40...44, .natural, false, "violin to contrabass, tremolo"),
        (45...46, .natural, true, "pizzicato, harp"),
        (47...47, .linear, true, "timpani"),
        (48...49, .natural, false, "string ensembles"),
        (50...51, .linear, false, "synth strings"),
        (52...53, .natural, false, "choir, voice"),
        (54...55, .linear, false, "synth voice, orchestra hit"),
        (56...59, .natural, false, "trumpet, trombone, tuba, muted trumpet"),
        (60...60, .string, false, "French horn"),
        (61...61, .natural, false, "brass section"),
        (62...63, .linear, false, "synth brass"),
        (64...67, .natural, false, "saxes"),
        (68...79, .string, false, "oboe, English horn, bassoon, clarinet, flutes, pipes"),
        (80...103, .linear, false, "leads, pads, synth effects"),
        (104...105, .string, true, "sitar, banjo"),
        (106...107, .natural, true, "shamisen, koto (no frets)"),
        (108...108, .linear, true, "kalimba"),
        (109...109, .string, false, "bagpipe"),
        (110...110, .natural, false, "fiddle"),
        (111...111, .string, false, "shanai"),
        (112...118, .linear, true, "percussion"),
        (119...127, .linear, false, "reverse cymbal, sound effects"),
    ]

    // Other soundfonts: the name decides. The first line that matches wins, so special cases come before general ones.
    // Whole words, singular or plural; "a b" = next to each other, "a+b" = both somewhere in the name.
    static let names: [(pick: Pick, fades: Bool, words: [String])] = [
        (.string, true, ["lead guitar", "lead gtr", "lead gt"]),
        (.linear, true, ["synth+piano", "fm+piano", "dx+piano", "fm+ep", "dx+ep"]),
        (.linear, false, ["synth", "syn", "synthesizer", "polysynth", "poly", "pad", "lead", "ld", "saw", "sawtooth", "square", "sine", "triangle",
                          "pulse", "wave", "analog", "moog", "fm", "dx", "acid", "techno", "808", "909", "303", "101", "chiptune", "8 bit"]),
        (.linear, false, ["organ", "hammond", "farfisa", "mellotron", "accordion", "bandoneon", "harmonium"]),
        (.linear, true, ["piano", "pianoforte", "ep", "rhodes", "wurli", "wurlitzer", "key", "keyboard", "clav", "clavinet", "clavichord",
                         "harpsichord", "harpsi", "celesta", "celeste"]),
        (.linear, false, ["bowed+vibraphone", "bowed+vibe", "bowed+marimba", "bowed+cymbal"]),
        (.linear, true, ["bell", "chime", "glockenspiel", "music box", "vibraphone", "vibe", "marimba", "xylophone", "mallet", "kalimba", "dulcimer",
                         "santur", "timpani", "drum", "drumkit", "kit", "percussion", "tom", "cymbal", "snare", "taiko"]),
        (.linear, false, ["hit", "noise", "fx", "sfx"]),
        (.string, false, ["french+horn", "fr horn", "english horn", "cor anglais"]),
        (.natural, false, ["sax", "saxophone", "trumpet", "cornet", "flugelhorn", "flugel", "trombone", "tuba", "sousaphone", "euphonium", "brass",
                           "horn section", "harmonica", "blues harp"]),
        (.string, false, ["flute", "piccolo", "oboe", "clarinet", "bassoon", "contrabassoon", "horn", "recorder", "ocarina", "whistle", "shakuhachi",
                          "bottle", "bagpipe", "shanai", "shenai", "shehnai", "duduk", "woodwind"]),
        (.natural, false, ["voice", "vocal", "vox", "choir", "chorale", "singer", "aah", "ahh", "ooh"]),
        (.natural, true, ["fretless", "slide guitar", "lap steel", "pedal steel", "hawaiian guitar"]),
        (.string, true, ["guitar", "gtr", "gt", "banjo", "ukulele", "ukelele", "mandolin", "sitar", "bouzouki", "lute", "balalaika", "charango",
                         "12 string", "nylon string", "steel string", "nylon str", "steel str", "12 str"]),
        (.natural, false, ["bowed+double bass", "arco+double bass", "bowed+upright bass", "arco+upright bass"]),
        (.natural, true, ["pizzicato", "pizz+string", "pizz+violin", "pizz+viola", "pizz+cello", "pizz+contrabass",
                          "upright+bass", "acoustic+bass", "acoustic+bs", "double bass", "doublebass", "string bass", "aco bass",
                          "harp", "koto", "guzheng", "shamisen", "oud"]),
        (.natural, false, ["contrabass", "contra bass", "contra bs", "violin", "viola", "violoncello", "cello", "fiddle", "erhu", "string"]),
        (.string, true, ["bass", "bs"]),
    ]

    static func sound(program: Int) -> Sound {
        programs.first { $0.range.contains(program) }.map { Sound(pick: $0.pick, fades: $0.fades) } ?? Sound(pick: .linear, fades: false)
    }

    // nil = the name says nothing.
    static func sound(name: String) -> Sound? {
        let words = split(name), all = Set(words), line = " " + words.joined(separator: " ") + " "
        for rule in rules where rule.words.contains(where: { w in
            w.together ? line.contains(w.line) : w.parts.allSatisfy(all.contains)
        }) { return rule.sound }
        return nil
    }

    static func sound(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Sound {
        if preset.msb == 0x78 { return Sound(pick: .linear, fades: true) }         // drum kits
        let unknown = Sound(pick: .linear, fades: false)
        if builtIn { return preset.msb == 0x79 ? sound(program: preset.program) : unknown }
        if generalMIDI && ((80...103).contains(preset.program) || preset.program >= 112) { return sound(program: preset.program) }   // "Solo Vox" is a synth there
        return sound(name: preset.name) ?? (generalMIDI ? sound(program: preset.program) : unknown)
    }

    static func pick(program: Int) -> Pick { sound(program: program).pick }
    static func pick(name: String) -> Pick? { sound(name: name)?.pick }
    static func pick(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Pick { sound(preset, builtIn: builtIn, generalMIDI: generalMIDI).pick }

    // A soundfont that follows the General MIDI list: nearly all programs exist and most of the names we know fit their number.
    static func isGeneralMIDI(_ presets: [Preset]) -> Bool {
        let main = presets.filter { $0.msb == 0x79 }
        guard Set(main.map(\.program)).count >= 110 else { return false }
        let known = main.compactMap { p in pick(name: p.name).map { $0 == pick(program: p.program) } }
        return known.count >= 40 && known.filter { $0 }.count * 10 >= known.count * 8
    }

    // MARK: words

    private struct Word { let parts: [String]; let together: Bool; let line: String }
    private static let rules = names.map { rule in
        (sound: Sound(pick: rule.pick, fades: rule.fades), words: rule.words.map { w -> Word in
            let parts = split(w)
            return Word(parts: parts, together: parts.count > 1 && !w.contains("+"), line: " " + parts.joined(separator: " ") + " ")
        })
    }

    // "MA5_SynthBass2" = ma 5 synth bass 2. Plural and singular are the same.
    static func split(_ name: String) -> [String] {
        let c = Array(name)
        var out: [String] = [], word = ""
        func end() {
            if word.hasSuffix("basses") || word.hasSuffix("brasses") { word.removeLast(2) }
            if word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") { word.removeLast() }
            if !word.isEmpty { out.append(word) }
            word = ""
        }
        for i in c.indices {
            guard c[i].isLetter || c[i].isNumber else { end(); continue }
            if i > 0, !word.isEmpty {
                let next = i + 1 < c.count && c[i + 1].isLowercase
                if c[i].isNumber != c[i - 1].isNumber || (c[i].isUppercase && (c[i - 1].isLowercase || next)) { end() }
            }
            word += c[i].lowercased()
        }
        end()
        return out
    }
}
