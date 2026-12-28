import SwiftUI
import AppKit

// What macPiano shows in its About window. The layout is shared with other apps: Views/AboutWindow (copied, not edited here).
struct AboutView: View {
    static let content = AboutContent(
        banners: [
            AboutBanner("macPiano", picture: picture("AboutMacPiano"), url: URL(string: "https://www.leaf.industries/macPiano")!),
            AboutBanner("Leaf Company", picture: picture("AboutLeaf"), url: URL(string: "https://www.leaf.industries")!),
        ],
        version: AboutVersion(AppVersion.current.number, build: AppVersion.currentBuild, beta: AppVersion.current.preLabel),
        notes: [["Made using Claude"]],
        badges: [AboutBadge("Support me on Ko-fi", picture: picture("AboutKofi"), url: URL(string: "https://ko-fi.com/yosemitejazz")!)],
        copyright: ["Copyright © 2026 Leaf Company. GPL-3.0 License."],
        closing: [
            ["Made with ", .heart, " for the Monochrome Projects."],
            ["by Leaf Company. Check the ", .link("GitHub repo", URL(string: "https://github.com/leafcompany/macPiano")!)],
        ]
    )

    private static func picture(_ name: String) -> AboutPicture {
        AboutPicture(light: NSImage(named: name + "Light"), dark: NSImage(named: name + "Dark"))
    }

    var body: some View {
        AboutWindowView(Self.content)
            // First time About is opened: the Experimental tab appears in Settings (no visible change here).
            .onAppear { ExperimentalFlags.shared.unlock() }
    }
}
