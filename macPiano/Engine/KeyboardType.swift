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

// The connected keyboards, the type and name of each one, and which one is being played. Settings > Keyboard.
// Every keyboard has its own type: Automatic (what macOS says, else the saved answer) or a fixed one.
final class KeyboardTypes: ObservableObject {
    static let shared = KeyboardTypes(watch: true)

    static let oldChoiceKey = "s.keyboardType"       // until 1.0.7: one type for every keyboard
    static let choicesKey = "s.keyboardTypes"        // keyboard id -> KeyboardType, 0 = Automatic
    static let namesKey = "s.keyboardNames"          // keyboard id -> name given by the user
    static let numbersKey = "s.keyboardNumbers"      // keyboard id -> type number of its key events
    // Keyboard id (until 1.0.7: type number) -> value
    static let answersKey = "s.keyboardAnswers"      // keyboards macOS does not know -> KeyboardType
    static let isoKeyKey = "s.keyboardISOKeys"       // key code of the ISO key next to Shift, if it is not 50

    private let defaults: UserDefaults
    private let detect: (Int) -> KeyboardType?
    private let list: () -> [ConnectedKeyboard]
    private let deviceOfSender: (UInt64) -> UInt64?
    private var senders: [UInt64: String] = [:]      // event sender -> keyboard id, "" = not a listed keyboard
    private var watcher: KeyboardWatcher?

    @Published private(set) var connected: [ConnectedKeyboard] = []
    @Published private(set) var activeID = ""        // the keyboard of the last key press
    @Published private var choices: [String: Int]
    @Published private var names: [String: String]
    @Published private var numbers: [String: Int]
    @Published private var answers: [String: Int]
    @Published private var isoKeys: [String: Int]
    // A keyboard nobody has identified yet: the main window opens the Identify Your Keyboard window for it.
    @Published private(set) var pending: String?

    init(defaults: UserDefaults = .standard, number: Int = KeyboardType.connectedNumber, watch: Bool = false,
         list: @escaping () -> [ConnectedKeyboard] = KeyboardList.connected,
         deviceOfSender: @escaping (UInt64) -> UInt64? = KeyboardList.device,
         detect: @escaping (Int) -> KeyboardType? = KeyboardType.detect) {
        self.defaults = defaults
        self.detect = detect
        self.list = list
        self.deviceOfSender = deviceOfSender
        choices = defaults.dictionary(forKey: KeyboardTypes.choicesKey) as? [String: Int] ?? [:]
        names = defaults.dictionary(forKey: KeyboardTypes.namesKey) as? [String: String] ?? [:]
        numbers = defaults.dictionary(forKey: KeyboardTypes.numbersKey) as? [String: Int] ?? [:]
        answers = defaults.dictionary(forKey: KeyboardTypes.answersKey) as? [String: Int] ?? [:]
        isoKeys = defaults.dictionary(forKey: KeyboardTypes.isoKeyKey) as? [String: Int] ?? [:]
        connected = KeyboardTypes.orPlaceholder(list())
        activeID = byNumber(number) ?? connected[0].id
        learn(number, for: activeID)
        migrate(number: number)
        updatePending()
        if watch { watcher = KeyboardWatcher { [weak self] in self?.refresh() } }
    }

    // No keyboard found (not expected): one entry, so there is always something to set.
    private static func orPlaceholder(_ keyboards: [ConnectedKeyboard]) -> [ConnectedKeyboard] {
        return keyboards.isEmpty ? [ConnectedKeyboard(id: "none", name: "Keyboard")] : keyboards
    }

    // A keyboard was connected or disconnected.
    func refresh() {
        senders = [:]
        let new = KeyboardTypes.orPlaceholder(list())
        if new != connected { connected = new }
        if !new.contains(where: { $0.id == activeID }) { activeID = new[0].id }
        updatePending()
    }

    // MARK: Moving older settings, once

    // The one type for every keyboard goes to the keyboards that are connected now, so nothing changes for them.
    private func migrate(number: Int) {
        guard defaults.object(forKey: KeyboardTypes.choicesKey) == nil else { return }
        let old: Int
        if let saved = defaults.object(forKey: KeyboardTypes.oldChoiceKey) as? Int {
            old = KeyboardType(rawValue: saved) == nil ? 0 : saved
        } else {
            old = KeyboardTypes.migrated(iso: defaults.bool(forKey: "x.isoKeys"), jis: defaults.bool(forKey: "x.jisKeys"), detected: detect(number))
        }
        for k in connected { choices[k.id] = old }
        defaults.set(choices, forKey: KeyboardTypes.choicesKey)
    }

    // The old Experimental toggles. Automatic if it finds the same keyboard, otherwise the old choice stays fixed,
    // so nobody loses the extra keys. If both were on, JIS won.
    static func migrated(iso: Bool, jis: Bool, detected: KeyboardType?) -> Int {
        let old: KeyboardType? = jis ? .jis : iso ? .iso : nil
        guard let old = old, old != detected else { return 0 }
        return old.rawValue
    }

    // MARK: Settings of one keyboard

    func choice(of id: String) -> Int { return choices[id].flatMap(KeyboardType.init)?.rawValue ?? 0 }
    func setChoice(_ value: Int, of id: String) {
        choices[id] = value
        defaults.set(choices, forKey: KeyboardTypes.choicesKey)
        updatePending()
    }

    func defaultName(of id: String) -> String { return connected.first { $0.id == id }?.name ?? "Keyboard" }
    // The built-in keyboard always keeps its name.
    func canRename(_ id: String) -> Bool { return id != KeyboardList.builtInID }
    func name(of id: String) -> String { return (canRename(id) ? names[id] : nil) ?? defaultName(of: id) }
    // Empty (or the default name) = back to the default name.
    func rename(_ id: String, to text: String) {
        guard canRename(id) else { return }
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        names[id] = name.isEmpty || name == defaultName(of: id) ? nil : name
        defaults.set(names, forKey: KeyboardTypes.namesKey)
    }

    private func saved(_ values: [String: Int], _ id: String) -> Int? {
        return values[id] ?? numbers[id].flatMap { values[String($0)] }
    }
    private func detected(_ id: String) -> KeyboardType? { return numbers[id].flatMap(detect) }

    // The fixed choice, else what macOS says, else the saved answer. ANSI until it is identified.
    func type(of id: String) -> KeyboardType {
        return KeyboardType(rawValue: choice(of: id)) ?? detected(id) ?? saved(answers, id).flatMap(KeyboardType.init) ?? .ansi
    }
    func extraKeys(of id: String) -> ExtraKeys {
        switch type(of: id) {
        case .ansi: return .none
        case .iso: return saved(isoKeys, id) == Int(ExtraKeys.section) ? .isoSwapped : .iso
        case .jis: return .jis
        }
    }
    // Of the keyboard that is being played.
    var extraKeys: ExtraKeys { return extraKeys(of: activeID) }

    // MARK: Which keyboard a key press came from

    // sender: the device that sent the event (0 = not known), number: the keyboard type number of the event.
    func keyPressed(sender: UInt64, number: Int) {
        let exact = keyboard(ofSender: sender)
        let id = exact ?? (connected.count == 1 ? connected[0].id : byNumber(number) ?? activeID)
        if exact != nil || connected.count == 1 { learn(number, for: id) }
        if id != activeID { activeID = id }
        updatePending()
    }
    private func keyboard(ofSender sender: UInt64) -> String? {
        if sender == 0 { return nil }
        if senders[sender] == nil {                  // looked up once per connected keyboard
            let device = deviceOfSender(sender)
            senders[sender] = device.flatMap { d in connected.first { $0.devices.contains(d) }?.id } ?? ""
        }
        return senders[sender].flatMap { $0.isEmpty ? nil : $0 }
    }
    // Without a sender: the keyboard in use if the number fits, else the first one it fits.
    private func byNumber(_ number: Int) -> String? {
        if numbers[activeID] == number, connected.contains(where: { $0.id == activeID }) { return activeID }
        return connected.first { numbers[$0.id] == number }?.id
    }
    private func learn(_ number: Int, for id: String) {
        guard numbers[id] != number else { return }
        numbers[id] = number
        defaults.set(numbers, forKey: KeyboardTypes.numbersKey)
    }

    // MARK: The Identify Your Keyboard window

    // Done: a choice made by the user sticks, so the picker shows that type (never Automatic, even when macOS says
    // the same). An unknown keyboard is also remembered for when the picker goes back to Automatic.
    func identify(_ type: KeyboardType, id: String, isoKey: UInt16? = nil) {
        if type == .iso, let key = isoKey {
            isoKeys[id] = Int(key)
            defaults.set(isoKeys, forKey: KeyboardTypes.isoKeyKey)
        }
        saveAnswer(type, id: id)
        setChoice(type.rawValue, of: id)
    }
    private func saveAnswer(_ type: KeyboardType, id: String) {
        guard detected(id) == nil else { return }
        answers[id] = type.rawValue
        defaults.set(answers, forKey: KeyboardTypes.answersKey)
        updatePending()
    }

    // Not Now, Esc or the close button: an unknown keyboard counts as ANSI and is not asked about again.
    // Nothing changes for a keyboard that already has a type.
    func dismiss(id: String) {
        if isUnknown(id) { saveAnswer(.ansi, id: id) }
    }

    private func isUnknown(_ id: String) -> Bool {
        return choice(of: id) == 0 && numbers[id] != nil && detected(id) == nil && saved(answers, id) == nil
    }
    private func updatePending() {
        let new = isUnknown(activeID) ? activeID : nil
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
