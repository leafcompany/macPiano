@testable import macPiano

extension KeyboardTypes {
    /// An ANSI keyboard for tests, whatever keyboard the Mac has.
    @MainActor static func ansi() -> KeyboardTypes {
        let keyboards = KeyboardTypes(defaults: MemoryDefaults(), number: 92)
        keyboards.setChoice(KeyboardType.ansi.rawValue, of: keyboards.activeID)
        return keyboards
    }
}
