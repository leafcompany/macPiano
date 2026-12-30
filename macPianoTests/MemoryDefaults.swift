import Foundation

// UserDefaults that live only in memory. A normal test suite leaves a file in ~/Library/Preferences, and
// removePersistentDomain only empties it. Reads never fall back to the saved settings of macPiano.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }

    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Double, forKey key: String) { values[key] = value }
    override func set(_ value: Float, forKey key: String) { values[key] = value }
    override func set(_ value: URL?, forKey key: String) { values[key] = value }

    override func bool(forKey key: String) -> Bool { (values[key] as? NSNumber)?.boolValue ?? false }
    override func integer(forKey key: String) -> Int { (values[key] as? NSNumber)?.intValue ?? 0 }
    override func double(forKey key: String) -> Double { (values[key] as? NSNumber)?.doubleValue ?? 0 }
    override func float(forKey key: String) -> Float { (values[key] as? NSNumber)?.floatValue ?? 0 }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func url(forKey key: String) -> URL? { values[key] as? URL }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func dictionaryRepresentation() -> [String: Any] { values }
}
