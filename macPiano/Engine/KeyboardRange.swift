import Foundation

// How many keys the on-screen keyboard has (Settings > Keyboard > Keyboard range, key s.keyboardRange).
//
// The keyboard always starts at MIDI note 0 (C-2). The nine lowest notes, 0...8 (C-2 to G#-2), are the "extra" keys, laid out
// like the extra bass keys of a Bosendorfer Imperial: the five white ones (C D E F G) are drawn dark blackish-gray, the four
// black ones stay normal. The "core" starts at the A above them (note 9) and is either
//   wide (default): 112 keys, A-2 ... C8 (notes 9...120), the whole range macPiano has always shown, or
//   standard:         88 keys, A-2 ... C6 (notes 9...96), a standard 88-key layout.
// Nothing above the top key is ever playable from the computer keyboard (see playable), so no sounding note is off screen.
enum KeyboardRange: Int, CaseIterable {
    case wide = 0
    case standard = 1

    static let `default`: KeyboardRange = .wide
    static let lowest = 0
    static let extraNotes = 0...8
    static let coreStart = 9
    // The lowest base C the computer keyboard can have (C-1). The A key plays the base note.
    static let lowestBase = 12

    var highest: Int { self == .wide ? 120 : 96 }
    var coreCount: Int { highest - KeyboardRange.coreStart + 1 }
    var extraCount: Int { KeyboardRange.extraNotes.count }
    var title: String { String(coreCount) + " keys + extra keys" + (self == .wide ? " (default)" : "") }

    // The highest octave shift (base 60 + 12 * shift): the top range is a C up to the top key, e.g. C7 to C8.
    var maxOctaveShift: Int { (highest - 12 - 60) / 12 }

    // True if a key exists for this note (what is on the keyboard is exactly what can be played).
    func contains(_ note: Int) -> Bool { note >= KeyboardRange.lowest && note <= highest }

    // The last note of the octave range for a base C: normally F above (base + 17), at the top range the top key.
    func topNote(base: Int) -> Int { min(base + 17, highest) }

    // The extra keys that are drawn dark: the white keys among notes 0...8.
    static func isExtraWhite(_ note: Int) -> Bool {
        return extraNotes.contains(note) && ![1, 3, 6, 8, 10].contains(note % 12)
    }

    // The keyboard window (61 notes, or fewer if the range is shorter) for a base note.
    func displayStart(base: Int) -> Int { max(KeyboardRange.lowest, min(highest - 60, base - 24)) }
}
