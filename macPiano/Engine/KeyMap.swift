import Foundation

// MARK: - Extra note keys of ISO and JIS keyboards (which one is in use: KeyboardTypes)

// Keys are physical key codes, so the same two positions work on both; only the printed characters differ:
//   50 kVK_ANSI_Grave         ISO `  (left of Z)       JIS: no such key
//   30 kVK_ANSI_RightBracket  ISO ]  (right of P, +2)  JIS [
//   42 kVK_ANSI_Backslash     ISO \  (next to Return)  JIS ]
// isoSwapped: on an ISO keyboard that macOS does not know as ISO, the key left of Z can report code 10 instead of 50.
enum ExtraKeys {
    case none, iso, isoSwapped, jis

    static let grave: UInt16 = 50
    static let section: UInt16 = 10          // kVK_ISO_Section
    static let rightBracket: UInt16 = 30
    static let backslash: UInt16 = 42

    // keyCode -> semitone offset from the base C: 50 = B below the A key's C, 30 = F# above the ' key's F, 42 = G above that.
    var notes: [UInt16: Int] {
        switch self {
        case .none: return [:]
        case .iso: return [ExtraKeys.grave: -1, ExtraKeys.rightBracket: 18, ExtraKeys.backslash: 19]
        case .isoSwapped: return [ExtraKeys.section: -1, ExtraKeys.rightBracket: 18, ExtraKeys.backslash: 19]
        case .jis: return [ExtraKeys.rightBracket: 18, ExtraKeys.backslash: 19]
        }
    }
    // With a scale on: the scale step each key plays (50 = the degree below step 0, 42 = step 11, the degree right
    // after '). Key 30 is silent: scale mode has white keys only.
    var scaleSteps: [UInt16: Int] {
        return [ExtraKeys.grave: -1, ExtraKeys.section: -1, ExtraKeys.backslash: 11].filter { notes[$0.key] != nil }
    }
    // Semitone offset -> the character printed on the key. JIS also prints : on the key that is ' elsewhere.
    var labels: [Int: String] {
        switch self {
        case .none: return [:]
        case .iso, .isoSwapped: return [-1: "`", 18: "]", 19: "\\"]
        case .jis: return [17: ":", 18: "[", 19: "]"]
        }
    }
    var codes: [UInt16] { return Array(notes.keys) }
}

// MARK: - Key map (physical key codes, so it matches Logic on any keyboard layout)

enum KeyMap {
    // keyCode -> semitone offset from the base C
    static let notes: [UInt16: Int] = [
        0: 0,    // A = C
        13: 1,   // W = C#
        1: 2,    // S = D
        14: 3,   // E = D#
        2: 4,    // D = E
        3: 5,    // F = F
        17: 6,   // T = F#
        5: 7,    // G = G
        16: 8,   // Y = G#
        4: 9,    // H = A
        32: 10,  // U = A#
        38: 11,  // J = B
        40: 12,  // K = C (octave up)
        31: 13,  // O = C#
        37: 14,  // L = D
        35: 15,  // P = D#
        41: 16,  // semicolon = E
        39: 17   // apostrophe = F
    ]
    static let labels: [Int: String] = [
        0: "A", 1: "W", 2: "S", 3: "E", 4: "D", 5: "F", 6: "T", 7: "G", 8: "Y",
        9: "H", 10: "U", 11: "J", 12: "K", 13: "O", 14: "L", 15: "P", 16: ";", 17: "'"
    ]
    static func isNoteKey(_ code: UInt16, extra: ExtraKeys = .none) -> Bool {
        return notes[code] != nil || extra.notes[code] != nil
    }
    // Letter drawn on the key that plays this semitone offset from the base C (scale off).
    static func label(forOffset o: Int, extra: ExtraKeys = .none) -> String? {
        return extra.labels[o] ?? labels[o]
    }
    // Letter for a scale step: 0...10 = A S D F G H J K L ; ', plus the steps of the extra keys (-1 and 11).
    static func scaleLabel(step: Int, extra: ExtraKeys = .none) -> String? {
        let code = step >= 0 && step < scaleRow.count ? scaleRow[step] : extra.scaleSteps.first { $0.value == step }?.key
        guard let key = code, let offset = notes[key] ?? extra.notes[key] else { return nil }
        return label(forOffset: offset, extra: extra)
    }

    // The white-key row, left to right. With a scale selected these play the scale steps 0...10.
    static let scaleRow: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]   // A S D F G H J K L ; '
    // Letters of the scale row, in the same order as scaleRow.
    static let scaleLabels: [String] = ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"]
    // The black-key letters (W E T Y U O P): silent while a scale is on.
    static let blackKeys: Set<UInt16> = [13, 14, 17, 16, 32, 31, 35]

    // Semitone offset from the base note for a note key, or nil if the key makes no sound (black keys with a scale on).
    static func offset(for code: UInt16, scale: Scale?, extra: ExtraKeys = .none) -> Int? {
        guard let scale = scale else { return notes[code] ?? extra.notes[code] }
        if let step = scaleRow.firstIndex(of: code) { return scale.offset(step: step) }
        if let step = extra.scaleSteps[code] { return scale.offset(step: step) }
        return nil
    }

    static let octaveDown: UInt16 = 6     // Z
    static let octaveUp: UInt16 = 7       // X
    static let velocityDown: UInt16 = 8   // C
    static let velocityUp: UInt16 = 9     // V
    static let bendDown: UInt16 = 18      // 1
    static let bendUp: UInt16 = 19        // 2
    static let sustain: UInt16 = 49       // Space
    static let sustainAlt: UInt16 = 48    // Tab
    static let tracked: [UInt16] = Array(notes.keys) + [octaveDown, octaveUp, velocityDown, velocityUp, bendDown, bendUp, sustain, sustainAlt]
    static func isMapped(_ code: UInt16) -> Bool {
        return tracked.contains(code)
    }
}

// The pitch bend value lives in its own tiny object so dragging it only redraws the bend control.
// Which notes are down. Kept apart from the engine so playing notes only redraws the keyboard and chord box,
// never the menus and pickers (which used to rebuild while a menu was open).
final class NoteState: ObservableObject {
    @Published var active = Set<Int>()       // keys lit on screen
    @Published var chord = ChordMemory()     // notes the chord display names (held + sustained)
}

// Which part of the key strip Touch Mode shows. Own object so scrolling only redraws the keyboard and the octave label.
final class TouchScrollState: ObservableObject {
    @Published var state = KeyScroll()
}

final class LevelState: ObservableObject {
    @Published var velocity = 100
    @Published var velocityLocked = false   // Harpsichord: velocity fixed at 120, slider keeps its value
    @Published var volume = 0.8
}

final class BendState: ObservableObject {
    @Published var value = 0.0    // where the slider is (see BendMotion), not exactly what sounds
    @Published var squish = 0.0   // -1...1: pushed against the left or right end
}

