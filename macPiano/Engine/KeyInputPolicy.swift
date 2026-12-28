import Foundation
import CoreGraphics

// When the hardware key-state poll may START a note.
// Key events only reach the app through the event monitor while macPiano really owns the keyboard.
// The poll reads the physical keyboard whoever has focus, so on its own it plays while Spotlight, Raycast,
// an input method or any other system panel is taking the typing. It may therefore only start a key when
// a mouse button went down inside macPiano and is still held (a control is tracking the mouse, which
// can stop key events). Releases are always taken from the poll (see PianoEngine.pollKeys).
enum KeyInputPolicy {
    // The device that sent a key event (IO registry number). Apple does not document this field; it is 0 for events
    // without a device, and KeyboardTypes then goes by the keyboard type number.
    static func sender(of event: CGEvent) -> UInt64 {
        guard let field = CGEventField(rawValue: 87) else { return 0 }
        return UInt64(bitPattern: event.getIntegerValueField(field))
    }

    // Which computer keys do anything. sustainKey: 0 = Space and Tab, 1 = Space only, 2 = Tab only (Settings).
    // The computer-keyboard piano works in Mouse Mode and Touch Mode alike (Round 49 reverted the Round 48 rule that
    // switched it off in Touch Mode). Unmapped keys are silently swallowed by the rule in PianoEngine.
    static func isActiveKey(_ code: UInt16, sustainKey: Int, extra: ExtraKeys = .none) -> Bool {
        if extra.notes[code] != nil { return true }
        if code == KeyMap.sustain { return sustainKey != 2 }
        if code == KeyMap.sustainAlt { return sustainKey != 1 }
        return KeyMap.isMapped(code)
    }

    // Z / X (and the octave buttons) change the octave in Mouse Mode only. In Touch Mode the octave follows the scroll
    // position (ScrollOctave), so these keys are swallowed silently.
    static func octaveShiftActive(touchMode: Bool) -> Bool { return !touchMode }

    // realPress: see PolledPresses. A 'down' reading alone is never enough: macOS can report a key as down for hours
    // after it was released (seen on key 42, \, while the keyboard itself reported it up).
    static func pollMayStart(suspended: Bool, mouseHeldInApp: Bool, modifiersDown: Bool, realPress: Bool) -> Bool {
        return !suspended && mouseHeldInApp && !modifiersDown && realPress
    }
}

// Decides which 'down' readings of the key-state poll are real presses, during one mouse press inside macPiano.
// What macOS does (logged in the app, 1.0.5): while macPiano is in the background every key reads 'up'. After it is
// activated, a wrong 'down' that macOS still holds for a released key comes back up to 0.3 s later, in the middle of
// the click that activated the window. That looks exactly like a key press, and is how \ started by itself.
// So: the click that brings macPiano forward never counts (mousePressCounts), and in later clicks a key counts only
// after it has read 'up' for settleTicks readings in a row since the mouse button went down.
// (CGEventSource's key-down counter cannot help: it is refreshed only every 0.5 s.)
struct PolledPresses {
    static let settleTicks = 10        // 0.1 s at 100 Hz
    static let ownedTicks = 50         // 0.5 s

    // ownedTicks: how many readings in a row macPiano has owned the keyboard when the mouse button goes down.
    static func mousePressCounts(ownedTicks: Int) -> Bool { return ownedTicks >= PolledPresses.ownedTicks }

    private var upTicks: [UInt16: Int] = [:]
    private var wasDown = Set<UInt16>()

    // No mouse button held in macPiano, or macPiano does not own the keyboard: start over.
    mutating func reset() {
        if !upTicks.isEmpty { upTicks.removeAll() }
        if !wasDown.isEmpty { wasDown.removeAll() }
    }

    // One reading of one key. True = a real press (reported once per press).
    mutating func read(_ code: UInt16, down: Bool) -> Bool {
        let settled = upTicks[code, default: 0] >= PolledPresses.settleTicks
        if !down {
            wasDown.remove(code)
            if !settled { upTicks[code, default: 0] += 1 }
            return false
        }
        if !settled { upTicks[code] = 0; return false }
        return wasDown.insert(code).inserted
    }
}
