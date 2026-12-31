import Foundation

// The highest strings of an acoustic piano have no dampers: they ring on for a moment after the key is released. Notes from
// F#5 up (MIDI 90, as they sound) do the same here, but softer and shorter than with Sustain, so the pedal still matters.
// How: the sampler ends every note with the release time of the instrument. macPiano loads a second copy of a piano whose
// release is longer and plays only these notes with it. Everything else (pedal, bends, repeats) works as for any other note.
enum HighStrings {
    static let first = 90
    // Seconds the sampler takes for 96 dB, so 27 dB per second on top of the note's own decay. Apple's piano has 0.99 (97 dB).
    static let release = 3.5

    // Acoustic pianos only. Apple's sounds go by number, soundfonts by name, or by number if the name says nothing and the
    // file follows the General MIDI list. The Electric Grand (2) isn't one of them.
    static let programs: Set<Int> = [0, 1, 3]
    private static let yes: Set<String> = ["piano", "pianoforte", "fortepiano", "honky", "honkytonk"]
    private static let maybe: Set<String> = ["grand", "upright"]   // also basses, harps, organs...
    private static let no: Set<String> = ["electric", "elec", "el", "e", "ep", "eps", "rhode", "rhodes", "wurli", "wurlitzer", "fm", "dx", "digital", "synth",
                                          "toy", "thumb", "cp", "bass", "contrabass", "bs", "slap", "string", "str", "pad", "choir", "voice", "vox", "bell", "organ", "harpsichord",
                                          "harpsi", "clav", "clavinet", "kit", "drum"]

    static func isAcousticPiano(_ preset: Preset, builtIn: Bool, generalMIDI: Bool) -> Bool {
        if preset.msb == 0x78 { return false }                                     // drum kits
        if builtIn { return preset.msb == 0x79 && programs.contains(preset.program) }
        let words = Set(AutomaticBend.split(preset.name))
        if !words.isDisjoint(with: no) || words.contains(where: { $0.hasSuffix("bass") }) { return false }
        if !words.isDisjoint(with: yes) { return true }
        if !words.isDisjoint(with: maybe) {
            // "Concert Grand" is a piano, "Grand Harp" isn't, and "Upright" with the number of a bass isn't either.
            let rest = AutomaticBend.split(preset.name).filter { !maybe.contains($0) }.joined(separator: " ")
            return AutomaticBend.sound(name: rest) == nil && !(32...39).contains(preset.program)
        }
        return generalMIDI && preset.msb == 0x79 && programs.contains(preset.program) && AutomaticBend.sound(name: preset.name) == nil
    }

    // Makes every release at least this long; false = nothing to change.
    static func soften(_ layers: inout [[String: Any]]) -> Bool {
        var changed = false
        for l in layers.indices {
            // Envelope 0 is the loudness, stage 5 its release.
            guard var envelopes = layers[l]["Envelopes"] as? [[String: Any]], let e = envelopes.firstIndex(where: { $0["ID"] as? Int == 0 }),
                  var stages = envelopes[e]["Stages"] as? [[String: Any]], let r = stages.firstIndex(where: { $0["stage"] as? Int == 5 }),
                  let time = stages[r]["time"] as? Double, time < release else { continue }
            stages[r]["time"] = release
            envelopes[e]["Stages"] = stages
            layers[l]["Envelopes"] = envelopes
            changed = true
        }
        return changed
    }
}
