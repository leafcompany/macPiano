import Foundation

// MARK: - Versions (semver with pre-releases: 1.0.0-rc1 < 1.0.0-rc2 < 1.0.0 < 1.0.1)

struct AppVersion: Comparable, Equatable {
    enum Part: Equatable {
        case num(Int)
        case text(String)
        // Semver: numeric identifiers sort before alphanumeric ones.
        static func < (a: Part, b: Part) -> Bool {
            switch (a, b) {
            case let (.num(x), .num(y)): return x < y
            case let (.text(x), .text(y)): return x < y
            case (.num, .text): return true
            case (.text, .num): return false
            }
        }
    }

    var core: [Int]        // major, minor, patch
    var pre: [Part]        // empty = final release

    var isPrerelease: Bool { !pre.isEmpty }

    // Parses tags and version strings robustly: "v1.0.0-rc1", "1.0.0-rc.1", "1.0.0 RC1", "1.0.0RC1", "V1.2", "1.0.0+build5".
    static func parse(_ raw: String) -> AppVersion? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }   // build metadata never counts
        for prefix in ["version", "release", "v"] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        let pattern = "^(\\d+)(?:\\.(\\d+))?(?:\\.(\\d+))?(?:(?:[-_ ]+|(?=[a-z]))([a-z0-9][a-z0-9._-]*))?$"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func group(_ i: Int) -> String? {
            guard let r = Range(m.range(at: i), in: s) else { return nil }
            return String(s[r])
        }
        guard let major = group(1).flatMap({ Int($0) }) else { return nil }
        let core = [major, group(2).flatMap { Int($0) } ?? 0, group(3).flatMap { Int($0) } ?? 0]
        return AppVersion(core: core, pre: group(4).map(parts) ?? [])
    }

    // "rc.1" and "rc1" both become [text rc, num 1].
    private static func parts(_ s: String) -> [Part] {
        var out: [Part] = []
        for token in s.split(whereSeparator: { ".-_".contains($0) }) {
            var current = ""
            var digits = false
            func flush() {
                guard !current.isEmpty else { return }
                out.append(digits ? .num(Int(current) ?? 0) : .text(current))
                current = ""
            }
            for ch in token {
                let isDigit = ch.isNumber
                if !current.isEmpty && isDigit != digits { flush() }
                digits = isDigit
                current.append(ch)
            }
            flush()
        }
        return out
    }

    static func < (a: AppVersion, b: AppVersion) -> Bool {
        if a.core != b.core { return a.core.lexicographicallyPrecedes(b.core) }
        if a.pre.isEmpty != b.pre.isEmpty { return !a.pre.isEmpty }   // a pre-release sorts below its final release
        for (x, y) in zip(a.pre, b.pre) where x != y { return x < y }
        return a.pre.count < b.pre.count
    }

    // "1.0.0", "1.1.0 Beta 1" or "1.0.0 RC 1"
    var display: String { return ([number] + [preLabel].compactMap { $0 }).joined(separator: " ") }

    var number: String { return core.map(String.init).joined(separator: ".") }

    // "Beta 1", "RC 1"; nil for a final release.
    var preLabel: String? {
        if pre.isEmpty { return nil }
        return pre.map { part in
            switch part {
            case .text(let t): return t == "rc" ? "RC" : t.capitalized
            case .num(let n): return String(n)
            }
        }.joined(separator: " ")
    }

    // The running app: CFBundleShortVersionString (numeric) plus the MacPianoPrerelease label (RC1, empty for a final release).
    static var current: AppVersion {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let label = (info?["MacPianoPrerelease"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        return parse(label.isEmpty ? short : short + "-" + label) ?? AppVersion(core: [1, 0, 0], pre: [])
    }
    static var currentBuild: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1" }
    // "1.1.0 Beta 1 (298)"
    static var currentDisplay: String { current.display + " (" + currentBuild + ")" }
    static var isBeta: Bool { current.isPrerelease }
}

// The 'Include Beta Releases' menu choice. Until the user picks, it follows the running build: ON for a pre-release
// (RC1), OFF for a final release. After that the saved choice sticks.
enum BetaPreference {
    static let key = "s.includeBetaReleases"
    static func isOn(defaults: UserDefaults = .standard, runningIsPrerelease: Bool = AppVersion.isBeta) -> Bool {
        defaults.object(forKey: key) == nil ? runningIsPrerelease : defaults.bool(forKey: key)
    }
    static func set(_ on: Bool, defaults: UserDefaults = .standard) { defaults.set(on, forKey: key) }
}

// Settings > General > Check for updates: how often macPiano looks for a new version by itself. Such a check is silent
// unless there is one, and it never downloads or installs anything.
enum UpdateFrequency: Int, CaseIterable {
    case onOpen = 0, daily, weekly, never
    static let key = "s.updateCheck"
    static let lastKey = "s.lastUpdateCheck"   // the last check that really read the list of versions

    var title: String {
        switch self {
        case .onOpen: return "When macPiano opens"
        case .daily: return "Every day"
        case .weekly: return "Every week"
        case .never: return "Never"
        }
    }

    static func saved(defaults: UserDefaults = .standard) -> UpdateFrequency {
        (defaults.object(forKey: key) as? Int).flatMap(UpdateFrequency.init) ?? .onOpen
    }
    func save(defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: UpdateFrequency.key) }

    static func lastCheck(defaults: UserDefaults = .standard) -> Date? { defaults.object(forKey: lastKey) as? Date }
    // Sparkle's own date also counts a check without internet, so macPiano keeps this one.
    static func checked(_ date: Date = Date(), defaults: UserDefaults = .standard) { defaults.set(date, forKey: lastKey) }

    // last = the last check of any kind that worked, nil = never. A date in the future (wrong clock) counts as due.
    func isDue(last: Date?, now: Date = Date(), atLaunch: Bool) -> Bool {
        let days: Double
        switch self {
        case .onOpen: return atLaunch
        case .never: return false
        case .daily: days = 1
        case .weekly: days = 7
        }
        guard let last, last <= now else { return true }
        return now.timeIntervalSince(last) >= days * 86400
    }
}

// MARK: - Sparkle: which updates, and what an error means in plain words

enum UpdateRules {
    // Sparkle channels: betas are published in the channel "beta", final releases without a channel (everybody gets those).
    static func channels(includeBeta: Bool) -> Set<String> { includeBeta ? ["beta"] : [] }

    // "1.1.0-beta2" (the feed's short version) -> "1.1.0 Beta 2"
    static func display(_ shortVersion: String) -> String { AppVersion.parse(shortVersion)?.display ?? shortVersion }

    enum Failure: Equatable { case notInApplications, offline, signature, download, install, other }

    // Sparkle's error codes (SUErrors.h). Checked by number, so the wording lives here and can be tested.
    static func failure(code: Int, underlying: String?) -> Failure {
        switch code {
        case 1003, 1005: return .notInApplications             // runs from the disk image, or macOS moved it to a hidden place
        case 3001, 3002, 4009: return .signature
        case 2000, 2001: return underlying == NSURLErrorDomain ? .offline : .download
        case 1000, 1002, 1004: return .offline
        case 3000, 4000...4012: return .install
        default: return .other
        }
    }

    // Sparkle's installer wraps the real reason (a wrong signature) in "installation failed", so the errors inside count too.
    static func failure(_ error: NSError) -> Failure {
        var chain: [NSError] = []
        var next: NSError? = error
        while let e = next, chain.count < 8 { chain.append(e); next = e.userInfo[NSUnderlyingErrorKey] as? NSError }
        if chain.contains(where: { $0.domain == "SUSparkleErrorDomain" && failure(code: $0.code, underlying: nil) == .signature }) { return .signature }
        return failure(code: error.code, underlying: chain.count > 1 ? chain[1].domain : nil)
    }

    static func message(_ failure: Failure) -> String {
        switch failure {
        case .notInApplications: return "Move macPiano to the Applications folder, open it from there and try again."
        case .offline: return "macPiano couldn't get the update information. Check your internet connection and try again."
        case .signature: return "This download isn't a genuine macPiano update, so it wasn't installed."
        case .download: return "The update couldn't be downloaded. Try again later."
        case .install: return "The update couldn't be installed. Your current version still works."
        case .other: return "Something went wrong. Your current version still works."
        }
    }
}
