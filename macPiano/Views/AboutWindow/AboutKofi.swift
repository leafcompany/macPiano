// Edit this in AboutWindow, not here. Version 1.1.0, pictures e2b10c15f93234585ef560472534968953051e2b2206649b1797a0e7cba875f2, checksum 4aed3ad3d286c3cfa96370186754b1c729d92b3f1350eed0ff9084658ef162ac
import Foundation

public extension AboutBadge {
    /// "Support me on Ko-fi", for light and dark mode.
    static let kofi = AboutBadge("Support me on Ko-fi", picture: .shared("AboutKofiLight", dark: "AboutKofiDark"),
                                 url: URL(string: "https://ko-fi.com/yosemitejazz")!)
}
