import Foundation
import Combine
import Carbon.HIToolbox

// The physical shape of the computer keyboard. It decides which extra note keys exist (ExtraKeys).
enum KeyboardType: Int, CaseIterable {
    case ansi = 1, iso, jis        // saved numbers, do not change

    var title: String {
        switch self {
        case .ansi: return "ANSI"
        case .iso: return "ISO"
        case .jis: return "JIS"
        }
    }
    var regions: String {
        switch self {
        case .ansi: return "United States, most of Asia and others"
        case .iso: return "Europe, Latin America and others"
        case .jis: return "Japan"
        }
    }

    // What macOS knows about a keyboard type number (LMGetKbdType, or the number every key event carries).
    // nil = macOS does not know it either.
    static func detect(_ number: Int) -> KeyboardType? {
        guard let n = Int16(exactly: number) else { return nil }
        switch Int(KBGetLayoutType(n)) {
        case kKeyboardANSI: return .ansi
        case kKeyboardISO: return .iso
        case kKeyboardJIS: return .jis
        default: return nil
        }
    }
    static var connectedNumber: Int { return Int(LMGetKbdType()) }

    static var inputSourceIsJapanese: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return false }
        let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String]
        return languages?.first?.hasPrefix("ja") ?? false
    }
}

// Which keyboard is in use and which extra note keys it has. Settings > Keyboard > Keyboard type.
// Automatic follows the keyboard of the last key press, so a built-in and an external keyboard each get their own keys.
final class KeyboardTypes: ObservableObject {
    static let shared = KeyboardTypes()

    static let choiceKey = "s.keyboardType"          // 0 = Automatic, else KeyboardType
    static let answersKey = "s.keyboardAnswers"      // keyboards macOS does not know: type number -> KeyboardType
    static let isoKeyKey = "s.keyboardISOKeys"       // type number -> key code of the ISO key next to Shift, if it is not 50

    private let defaults: UserDefaults
    private let detect: (Int) -> KeyboardType?
    @Published var choice: Int { didSet { defaults.set(choice, forKey: KeyboardTypes.choiceKey); updatePending() } }
    @Published private(set) var number: Int
    @Published private(set) var answers: [String: Int]
    @Published private(set) var isoKeys: [String: Int]
    // A keyboard nobody has identified yet: the main window opens the Identify Your Keyboard window for it.
    @Published private(set) var pending: Int?

    init(defaults: UserDefaults = .standard, number: Int = KeyboardType.connectedNumber,
         detect: @escaping (Int) -> KeyboardType? = KeyboardType.detect) {
        self.defaults = defaults
        self.detect = detect
        self.number = number
        answers = defaults.dictionary(forKey: KeyboardTypes.answersKey) as? [String: Int] ?? [:]
        isoKeys = defaults.dictionary(forKey: KeyboardTypes.isoKeyKey) as? [String: Int] ?? [:]
        if let saved = defaults.object(forKey: KeyboardTypes.choiceKey) as? Int {
            choice = KeyboardType(rawValue: saved) == nil ? 0 : saved
        } else {
            choice = KeyboardTypes.migrated(iso: defaults.bool(forKey: "x.isoKeys"), jis: defaults.bool(forKey: "x.jisKeys"), detected: detect(number))
            defaults.set(choice, forKey: KeyboardTypes.choiceKey)
        }
        updatePending()
    }

    // The old Experimental toggles. Automatic if it finds the same keyboard, otherwise the old choice stays fixed,
    // so nobody loses the extra keys. If both were on, JIS won.
    static func migrated(iso: Bool, jis: Bool, detected: KeyboardType?) -> Int {
        let old: KeyboardType? = jis ? .jis : iso ? .iso : nil
        guard let old = old, old != detected else { return 0 }
        return old.rawValue
    }

    var detected: KeyboardType? { return detect(number) }
    // The type in use: the fixed choice, else what macOS says, else the saved answer. ANSI until it is identified.
    var current: KeyboardType {
        return KeyboardType(rawValue: choice) ?? detected ?? answers[String(number)].flatMap(KeyboardType.init) ?? .ansi
    }
    var extraKeys: ExtraKeys {
        switch current {
        case .ansi: return .none
        case .iso: return isoKeys[String(number)] == Int(ExtraKeys.section) ? .isoSwapped : .iso
        case .jis: return .jis
        }
    }

    // Every key press says which keyboard it came from.
    func keyPressed(on newNumber: Int) {
        guard newNumber != number else { return }
        number = newNumber
        updatePending()
    }

    // Done in the window: a choice made by the user sticks, so the picker shows that type (never Automatic, even when
    // macOS says the same). An unknown keyboard is also remembered for when the picker goes back to Automatic.
    func identify(_ type: KeyboardType, number n: Int, isoKey: UInt16? = nil) {
        if type == .iso, let key = isoKey {
            isoKeys[String(n)] = key == ExtraKeys.section ? Int(key) : nil
            defaults.set(isoKeys, forKey: KeyboardTypes.isoKeyKey)
        }
        saveAnswer(type, number: n)
        choice = type.rawValue
    }
    private func saveAnswer(_ type: KeyboardType, number n: Int) {
        guard detect(n) == nil else { return }
        answers[String(n)] = type.rawValue
        defaults.set(answers, forKey: KeyboardTypes.answersKey)
        updatePending()
    }

    // Not Now, Esc or the close button: an unknown keyboard counts as ANSI and is not asked about again.
    // Nothing changes for a keyboard that already has a type.
    func dismiss(number n: Int) {
        if detect(n) == nil, answers[String(n)] == nil, choice == 0 { saveAnswer(.ansi, number: n) }
    }

    private func updatePending() {
        let unknown = choice == 0 && detected == nil && answers[String(number)] == nil
        let new = unknown ? number : nil
        if pending != new { pending = new }
    }
}

// The steps of the Identify Your Keyboard window, without any UI.
struct KeyboardIdentification: Equatable {
    enum Step { case press, retry, confirm, choose }
    enum Key { static let z: UInt16 = 6 }

    var step = Step.press
    var selection = KeyboardType.ansi
    private(set) var first = KeyboardType.ansi    // the recognized type (or the one in use): top of the list
    private(set) var isoKey: UInt16?       // the ISO key that was pressed (50 or 10)

    // The recognized type first, then ANSI, ISO, JIS. Clicking another type does not move the rows.
    var order: [KeyboardType] { return [first] + KeyboardType.allCases.filter { $0 != first } }

    var listens: Bool { return step == .press || step == .retry }

    // A key press while the window listens. Only the position counts, not the printed character.
    // Next to the left Shift: ISO has its extra key there (50, or 10 on a keyboard macOS does not know), ANSI and JIS have Z.
    mutating func press(_ code: UInt16, japanese: Bool) {
        guard listens else { return }
        switch code {
        case ExtraKeys.grave, ExtraKeys.section:
            isoKey = code
            show(.iso, .confirm)
        case Key.z:
            isoKey = nil
            show(japanese ? .jis : .ansi, .confirm)
        default:
            step = .retry
        }
    }
    mutating func chooseManually(current: KeyboardType) {
        isoKey = nil
        show(current, .choose)
    }
    private mutating func show(_ type: KeyboardType, _ next: Step) {
        first = type
        selection = type
        step = next
    }
    mutating func back() {
        isoKey = nil
        step = .press
    }
}
