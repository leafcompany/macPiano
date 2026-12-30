import Foundation

// Bend style > Automatic: which bend each instrument gets. Liz's choices; change them here, nowhere else.
// Keyboards and synths: linear. Fretted strings and classical winds: String Bend. Strings without frets, jazz winds and
// voices: Natural Bend.
enum AutomaticBend {
    enum Pick: Equatable {
        case linear, string, natural
        var style: GuitarStyle? { self == .linear ? nil : (self == .string ? .rock : .slide) }
    }

    // Apple's sounds and General MIDI soundfonts, programs counted from 0.
    static let programs: [(range: ClosedRange<Int>, pick: Pick, what: String)] = [
        (0...21, .linear, "pianos, mallets, organs, accordion"),
        (22...22, .natural, "harmonica"),
        (23...23, .linear, "tango accordion"),
        (24...31, .string, "guitars"),
        (32...32, .natural, "acoustic (upright) bass"),
        (33...34, .string, "fingered and picked bass"),
        (35...35, .natural, "fretless bass"),
        (36...37, .string, "slap bass"),
        (38...39, .linear, "synth bass"),
        (40...46, .natural, "violin to contrabass, tremolo, pizzicato, harp"),
        (47...47, .linear, "timpani"),
        (48...49, .natural, "string ensembles"),
        (50...51, .linear, "synth strings"),
        (52...53, .natural, "choir, voice"),
        (54...55, .linear, "synth voice, orchestra hit"),
        (56...59, .natural, "trumpet, trombone, tuba, muted trumpet"),
        (60...60, .string, "French horn"),
        (61...61, .natural, "brass section"),
        (62...63, .linear, "synth brass"),
        (64...67, .natural, "saxes"),
        (68...79, .string, "oboe, English horn, bassoon, clarinet, flutes, pipes"),
        (80...103, .linear, "leads, pads, synth effects"),
        (104...105, .string, "sitar, banjo"),
        (106...107, .natural, "shamisen, koto (no frets)"),
        (108...108, .linear, "kalimba"),
        (109...109, .string, "bagpipe"),
        (110...110, .natural, "fiddle"),
        (111...111, .string, "shanai"),
        (112...127, .linear, "percussion, sound effects"),
    ]

    // Other soundfonts: the name decides. The first line that matches wins, so special cases come before general ones.
    // Whole words, singular or plural; "a b" = next to each other, "a+b" = both somewhere in the name.
    static let names: [(pick: Pick, words: [String])] = [
        (.string, ["lead guitar", "lead gtr", "lead gt"]),
        (.linear, ["synth", "syn", "synthesizer", "polysynth", "poly", "pad", "lead", "ld", "saw", "sawtooth", "square", "sine", "triangle",
                   "pulse", "wave", "analog", "moog", "fm", "dx", "acid", "techno", "808", "909", "303", "101", "chiptune", "8 bit"]),
        (.linear, ["piano", "pianoforte", "ep", "rhodes", "wurli", "wurlitzer", "key", "keyboard", "clav", "clavinet", "clavichord",
                   "harpsichord", "harpsi", "celesta", "celeste", "organ", "hammond", "farfisa", "mellotron", "accordion", "bandoneon", "harmonium"]),
        (.linear, ["bell", "chime", "glockenspiel", "music box", "vibraphone", "vibe", "marimba", "xylophone", "mallet", "kalimba", "dulcimer",
                   "santur", "timpani", "drum", "drumkit", "kit", "percussion", "tom", "cymbal", "snare", "taiko", "hit", "noise", "fx", "sfx"]),
        (.string, ["french+horn", "fr horn", "english horn", "cor anglais"]),
        (.natural, ["sax", "saxophone", "trumpet", "cornet", "flugelhorn", "flugel", "trombone", "tuba", "sousaphone", "euphonium", "brass",
                    "horn section", "harmonica", "blues harp"]),
        (.string, ["flute", "piccolo", "oboe", "clarinet", "bassoon", "contrabassoon", "horn", "recorder", "ocarina", "whistle", "shakuhachi",
                   "bottle", "bagpipe", "shanai", "shenai", "shehnai", "duduk", "woodwind"]),
        (.natural, ["voice", "vocal", "vox", "choir", "chorale", "singer", "aah", "ahh", "ooh"]),
        (.natural, ["fretless", "slide guitar", "lap steel", "pedal steel", "hawaiian guitar"]),
        (.string, ["guitar", "gtr", "gt", "banjo", "ukulele", "ukelele", "mandolin", "sitar", "bouzouki", "lute", "balalaika", "charango",
                   "12 string", "nylon string", "steel string", "nylon str", "steel str", "12 str"]),
        (.natural, ["upright+bass", "acoustic+bass", "acoustic+bs", "double bass", "doublebass", "string bass", "contrabass", "contra bass", "contra bs", "aco bass",
                    "violin", "viola", "violoncello", "cello", "fiddle", "erhu", "harp", "koto", "guzheng", "shamisen", "oud", "string", "pizzicato"]),
        (.string, ["bass", "bs"]),
    ]

    static func pick(program: Int) -> Pick { programs.first { $0.range.contains(program) }?.pick ?? .linear }

    // nil = the name says nothing.
    static func pick(name: String) -> Pick? {
        let words = split(name), all = Set(words), line = " " + words.joined(separator: " ") + " "
        for rule in rules where rule.words.contains(where: { w in
            w.together ? line.contains(w.line) : w.parts.allSatisfy(all.contains)
        }) { return rule.pick }
        return nil
    }

    static func pick(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Pick {
        if preset.msb == 0x78 { return .linear }                                   // drum kits
        if builtIn { return preset.msb == 0x79 ? pick(program: preset.program) : .linear }
        if generalMIDI && ((80...103).contains(preset.program) || preset.program >= 112) { return .linear }   // "Solo Vox" is a synth there
        return pick(name: preset.name) ?? (generalMIDI ? pick(program: preset.program) : .linear)
    }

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
        (pick: rule.pick, words: rule.words.map { w -> Word in
            let parts = split(w)
            return Word(parts: parts, together: parts.count > 1 && !w.contains("+"), line: " " + parts.joined(separator: " ") + " ")
        })
    }

    // "MA5_SynthBass2" = ma 5 synth bass 2. Plural and singular are the same.
    static func split(_ name: String) -> [String] {
        let c = Array(name)
        var out: [String] = [], word = ""
        func end() {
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
