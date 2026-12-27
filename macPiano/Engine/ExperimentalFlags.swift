import Foundation
import Combine

// Experimental feature flags (About > Experimental Features...). Saved in UserDefaults, all OFF by default.
enum FlagCategory: String, CaseIterable {
    case appearance, sound, keyboard

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .sound: return "Sound"
        case .keyboard: return "Keyboard"
        }
    }
}

enum ExperimentalFlag: String, CaseIterable {
    case liquidGlassSwitches
    case logoSymbol
    case harpsichordVelocity
    case hideMIDIStatus
    case isoKeys
    case jisKeys

    var key: String { "x." + rawValue }
    var category: FlagCategory {
        switch self {
        case .liquidGlassSwitches, .logoSymbol, .hideMIDIStatus: return .appearance
        case .harpsichordVelocity: return .sound
        case .isoKeys, .jisKeys: return .keyboard
        }
    }
    var title: String {
        switch self {
        case .liquidGlassSwitches: return "Liquid Glass Sustain & Scroll switch"
        case .logoSymbol: return "Use an SF Symbol as the logo"
        case .harpsichordVelocity: return "Velocity control on Harpsichord"
        case .hideMIDIStatus: return "Hide MIDI status"
        case .isoKeys: return "Extra keys for ISO keyboards"
        case .jisKeys: return "Extra keys for JIS keyboards"
        }
    }
    var summary: String {
        switch self {
        case .liquidGlassSwitches: return "The switch button turns into clear Liquid Glass while you press it."
        case .logoSymbol: return "Replaces the macPiano logo in the main window with an SF Symbol of your choice."
        case .harpsichordVelocity: return "Keep velocity adjustable on harpsichords instead of fixing it at 120."
        case .hideMIDIStatus: return "Hides the MIDI device line under the keyboard."
        case .isoKeys: return "` plays B below, ] plays F\u{266F} and \\ plays G above."
        case .jisKeys: return "[ plays F\u{266F} and ] plays G above."
        }
    }
    // Needs macOS 26 or later (Liquid Glass).
    var isAvailable: Bool {
        switch self {
        case .liquidGlassSwitches:
            if #available(macOS 26, *) { return true }
            return false
        case .harpsichordVelocity, .logoSymbol, .hideMIDIStatus, .isoKeys, .jisKeys: return true
        }
    }
    var unavailableReason: String? {
        isAvailable ? nil : "Needs macOS 26 or later."
    }
}

final class ExperimentalFlags: ObservableObject {
    static let shared = ExperimentalFlags()

    private let defaults: UserDefaults
    @Published private(set) var values: [String: Bool] = [:]
    // The Settings > Experimental tab stays hidden until the About window has been opened once (then it stays).
    static let unlockedKey = "s.experimentalUnlocked"
    @Published private(set) var unlocked: Bool
    // The symbol shown by the logoSymbol flag (always a valid SF Symbol name).
    static let logoSymbolKey = "x.logoSymbolName"
    @Published private(set) var logoSymbolName: String

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        unlocked = defaults.bool(forKey: ExperimentalFlags.unlockedKey)
        logoSymbolName = SymbolCatalog.effective(defaults.string(forKey: ExperimentalFlags.logoSymbolKey))
        for f in ExperimentalFlag.allCases { values[f.key] = defaults.bool(forKey: f.key) }
    }

    // A flag that is not available on this system is always off, whatever was saved.
    func isOn(_ flag: ExperimentalFlag) -> Bool { flag.isAvailable && (values[flag.key] ?? false) }

    func set(_ flag: ExperimentalFlag, _ on: Bool) {
        defaults.set(on, forKey: flag.key)
        values[flag.key] = on
        // A keyboard is either ISO or JIS: turning one on turns the other off.
        if on, flag == .isoKeys { set(.jisKeys, false) }
        if on, flag == .jisKeys { set(.isoKeys, false) }
    }

    // The extra note keys in use. Both flags can only be on if the saved settings were edited by hand; JIS wins then.
    var extraKeys: ExtraKeys { isOn(.jisKeys) ? .jis : isOn(.isoKeys) ? .iso : .none }

    // Picks the logo symbol. An invalid name is ignored (returns false) and nothing changes.
    @discardableResult
    func setLogoSymbol(_ typed: String) -> Bool {
        guard let name = SymbolCatalog.resolve(typed) else { return false }
        defaults.set(name, forKey: ExperimentalFlags.logoSymbolKey)
        logoSymbolName = name
        return true
    }

    // Called whenever the About window opens; only the first call changes anything.
    func unlock() {
        guard !unlocked else { return }
        defaults.set(true, forKey: ExperimentalFlags.unlockedKey)
        unlocked = true
    }
}
