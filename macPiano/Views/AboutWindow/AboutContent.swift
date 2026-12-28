// Edit this in AboutWindow, not here. Version 1.1.0, pictures none, checksum bdab0611368d8ac4d3e1482bc1dc593dd69c6811fca4a73a3048bb37eaeb1e4c
import SwiftUI
import AppKit

/// Everything an app decides about its About window. The layout itself is in AboutWindowView.
public struct AboutContent {
    /// Full-width pictures at the top, one below the other.
    public var banners: [AboutBanner]
    public var version: AboutVersion
    /// Lines right below the version, for example "Made using Claude".
    public var notes: [AboutLine]
    /// Clickable pictures between the version and the copyright, for example Ko-fi. Empty = none.
    public var badges: [AboutBadge]
    /// Copyright and license.
    public var copyright: AboutLine
    /// The last lines, for example the heart line and the link to the code.
    public var closing: [AboutLine]

    public init(banners: [AboutBanner], version: AboutVersion, notes: [AboutLine] = [], badges: [AboutBadge] = [],
                copyright: AboutLine, closing: [AboutLine] = []) {
        self.banners = banners
        self.version = version
        self.notes = notes
        self.badges = badges
        self.copyright = copyright
        self.closing = closing
    }
}

/// A picture for light and dark mode. Without a dark one, the light one is used in both.
public struct AboutPicture {
    public var light: NSImage?
    public var dark: NSImage?

    public init(light: NSImage?, dark: NSImage? = nil) {
        self.light = light
        self.dark = dark
    }

    func image(dark isDark: Bool) -> NSImage? { isDark ? dark ?? light : light }

    /// Pictures from AboutWindow.xcassets, for the ready-made banners and badges.
    static func shared(_ light: String, dark: String? = nil) -> AboutPicture {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        return AboutPicture(light: bundle.image(forResource: light), dark: dark.flatMap { bundle.image(forResource: $0) })
    }
}

public struct AboutBanner {
    public var picture: AboutPicture
    /// Shown behind the picture, for pictures with transparent parts.
    public var background: Color?
    /// Opened by a click. Without one, the banner is only a picture.
    public var url: URL?
    /// Read by VoiceOver.
    public var label: String

    public init(_ label: String, picture: AboutPicture, background: Color? = nil, url: URL? = nil) {
        self.label = label
        self.picture = picture
        self.background = background
        self.url = url
    }
}

public struct AboutBadge {
    public var picture: AboutPicture
    public var width: CGFloat
    public var url: URL
    /// Read by VoiceOver.
    public var label: String

    public init(_ label: String, picture: AboutPicture, width: CGFloat = 258, url: URL) {
        self.label = label
        self.picture = picture
        self.width = width
        self.url = url
    }
}

public struct AboutVersion {
    public var number: String
    /// Shown in parentheses after the number. nil = not shown.
    public var build: String?
    /// For example "Beta 3", on its own line below the version. nil or empty = a final version, no line.
    public var beta: String?

    public init(_ number: String, build: String? = nil, beta: String? = nil) {
        self.number = number
        self.build = build
        self.beta = beta
    }

    var text: String {
        guard let build, !build.isEmpty else { return "Version " + number }
        return "Version " + number + " (" + build + ")"
    }

    var betaText: String? {
        guard let beta, !beta.isEmpty else { return nil }
        return beta
    }
}

/// One line of text, made of parts: ["Made with ", .heart, " in Guatemala."]
public typealias AboutLine = [AboutPart]

public enum AboutPart: ExpressibleByStringLiteral {
    case text(String)
    /// Text in the secondary (gray) color.
    case dimmed(String)
    case heart
    case link(String, URL)

    public init(stringLiteral value: String) { self = .text(value) }

    var isLink: Bool {
        if case .link = self { return true }
        return false
    }
}
