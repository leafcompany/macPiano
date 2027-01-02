// How many keys the on-screen keyboard has (Settings > Keyboard > Keyboard range, key s.keyboardRange).
//
// Both ranges are a "core" plus nine "extra" keys directly below it, laid out like the extra bass keys of a Bosendorfer
// Imperial: the five white ones (C D E F G) are drawn dark blackish-gray, the four black ones stay normal.
//   wide (default): 112 keys, A-2 ... C8 (notes 9...120) plus the extras 0...8 (C-2 to G#-2): the whole range macPiano has
//                   always shown, 121 keys.
//   standard:       88 keys at REAL PIANO PITCH, A0 ... C8 in scientific pitch = notes 21...108 (A-1 to C7 in macPiano's
//                   Logic-style naming, where 60 = C3), plus the extras 12...20 (C-1 to G#-1): 97 keys, a Bosendorfer Imperial.
// Nothing above the top key is ever playable from the computer keyboard (see contains), so no sounding note is off screen.
enum KeyboardRange: Int, CaseIterable {
    case wide = 0
    case standard = 1

    static let `default`: KeyboardRange = .wide
    // The lowest base C of the 88 layout (C-1); the wide layout reaches C-2 (base 0). The A key plays the base note.
    static let lowestBase = 12

    // The lowest key of the keyboard (the first extra key).
    var lowest: Int { self == .wide ? 0 : 12 }
    var coreStart: Int { self == .wide ? 9 : 21 }
    var highest: Int { self == .wide ? 120 : 108 }
    var extraNotes: ClosedRange<Int> { lowest...(coreStart - 1) }
    var coreCount: Int { highest - coreStart + 1 }
    var extraCount: Int { extraNotes.count }
    var title: String { String(coreCount) + " keys + extra keys" + (self == .wide ? " (default)" : "") }

    // The highest octave shift (base 60 + 12 * shift): the top range is a C up to the top key, e.g. C7 to C8 (wide), C6 to C7 (88).
    var maxOctaveShift: Int { (highest - 12 - 60) / 12 }

    // The lowest octave shift: the range's lowest range starts on a C at or above its lowest key (wide: C-2 to F-1 = base 0,
    // shift -5; 88: C-1 to F0 = base 12, shift -4). The Settings limit (+/-1...4) applies, except that at the largest limit
    // (4) the whole keyboard is reachable, so the wide range's C-2 range is too.
    func minOctaveShift(limit: Int) -> Int {
        let floor = (lowest + 11) / 12 * 12   // first C at or above the lowest key
        let lowestShift = (floor - 60) / 12
        return limit >= 4 ? lowestShift : -limit
    }

    // True if a key exists for this note (what is on the keyboard is exactly what can be played).
    func contains(_ note: Int) -> Bool { note >= lowest && note <= highest }

    // The last note of the octave range for a base C: the highest one the computer keys really play. Without a scale that
    // is the F above (base + 17), or the G above it on ISO and JIS keyboards. At the top range it is the last one on the keyboard.
    func topNote(base: Int, scale: Scale? = nil, extra: ExtraKeys = .none) -> Int {
        let codes = Array(KeyMap.notes.keys) + extra.codes
        return codes.compactMap { KeyMap.offset(for: $0, scale: scale, extra: extra) }.map { base + $0 }.filter { $0 <= highest }.max() ?? base
    }

    // The extra keys that are drawn dark: the white keys among the nine extra notes.
    func isExtraWhite(_ note: Int) -> Bool {
        return extraNotes.contains(note) && ![1, 3, 6, 8, 10].contains(note % 12)
    }

    // Whether the key is DRAWN dark. Only with the scale OFF: the scale keyboard shows plain white keys
    // (a dark key between white ones looks like a black note turned white), so no key is dark there.
    func drawsDark(_ note: Int, scaleOn: Bool) -> Bool {
        return !scaleOn && isExtraWhite(note)
    }

    // The keyboard window (61 notes, or fewer if the range is shorter) for a base note.
    func displayStart(base: Int) -> Int { max(lowest, min(highest - 60, base - 24)) }
}
