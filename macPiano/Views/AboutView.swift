import SwiftUI
import AppKit

// What macPiano shows in its About window. The layout, the Leaf Company banner and the Ko-fi badge are
// shared with other apps: Views/AboutWindow (copied, not edited here).
struct AboutView: View {
    static let content = AboutContent(
        banners: [
            AboutBanner("macPiano",
                        picture: AboutPicture(light: NSImage(named: "AboutMacPianoLight"), dark: NSImage(named: "AboutMacPianoDark")),
                        url: URL(string: "https://www.leaf.industries/macPiano")!),
            .leafCompany,
        ],
        version: AboutVersion(AppVersion.current.number, build: AppVersion.currentBuild, beta: AppVersion.current.preLabel),
        notes: [["Made using Claude"]],
        badges: [.kofi],
        copyright: ["Copyright © 2026 Leaf Company. GPL-3.0 License."],
        closing: [
            ["Made with ", .heart, " for the Monochrome Projects."],
            ["by Leaf Company. Check the ", .link("GitHub repo", URL(string: "https://github.com/leafcompany/macPiano")!)],
        ]
    )

    var body: some View {
        AboutWindowView(Self.content)
            // First time About is opened: the Experimental tab appears in Settings (no visible change here).
            .onAppear { ExperimentalFlags.shared.unlock() }
    }
}
