import SwiftUI
import AppKit

// Draws the blocks of ReleaseNotes with native SwiftUI only (no web view).
struct ReleaseNotesView: View {
    let blocks: [ReleaseNotes.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                row(block)
            }
        }
        // A link opens in the browser, and only a web link.
        .environment(\.openURL, OpenURLAction { ReleaseNotes.isWebLink($0) ? .systemAction : .discarded })
    }

    private func text(_ s: String) -> Text { Text(ReleaseNotes.attributed(s)) }

    @ViewBuilder private func row(_ block: ReleaseNotes.Block) -> some View {
        switch block {
        case .heading(let level, let t): text(t).font(.system(size: level == 1 ? 15 : 13, weight: .semibold)).padding(.top, 4)
        case .paragraph(let t): text(t)
        case .item(let depth, let marker, let t):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                text(t)
            }
            .padding(.leading, CGFloat(depth) * 14)
        case .quote(let t): text(t).foregroundColor(.secondary).padding(.leading, 14)
        case .code(let c): Text(c).font(.system(size: 11, design: .monospaced))
        case .image(let url, let alt): ReleaseImage(url: url, alt: alt)
        case .details(let summary, let open, let inside): ReleaseDetails(summary: summary, blocks: inside, isOpen: open)
        case .rule: Divider()
        }
    }
}

private struct ReleaseDetails: View {
    let summary: String
    let blocks: [ReleaseNotes.Block]
    @State var isOpen: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            // AnyView: a section can hold another section.
            AnyView(ReleaseNotesView(blocks: blocks)).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(ReleaseNotes.attributed(summary))
                .textSelection(.disabled)
                .contentShape(Rectangle())
                .onTapGesture { isOpen.toggle() }   // the words open it too, as on GitHub
        }
    }
}

private struct ReleaseImage: View {
    let url: URL
    let alt: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit().accessibilityLabel(alt)
            } else {
                Color.clear.frame(height: 0)   // something has to be there, or the loading never starts
            }
        }
        .task(id: url) { image = await ReleaseImageLoader.load(url) }
    }
}

// Loads one picture without cookies or a cache. Every redirect has to be a GitHub address too.
final class ReleaseImageLoader: NSObject, URLSessionTaskDelegate {
    static let maxBytes = 10_000_000

    static func load(_ url: URL) async -> NSImage? {
        guard ReleaseNotes.isAllowedImage(url) else { return nil }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (file, response) = try? await session.download(for: URLRequest(url: url, timeoutInterval: 20), delegate: ReleaseImageLoader()) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxBytes,
              let data = try? Data(contentsOf: file) else { return nil }
        return NSImage(data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        ReleaseNotes.isAllowedImage(request.url, redirect: true) ? request : nil
    }
}
