// Edit this in AboutWindow, not here. Version 1.1.0, pictures none, checksum 82b1eaa2eb5f97b3752663ab61e92e2727ab828ea5d0d9df4f61254168e51a1c
import SwiftUI
import AppKit

/// The About window. Put it in a `Window` scene with `.windowResizability(.contentSize)`.
public struct AboutWindowView: View {
    public static let width: CGFloat = 320
    private let content: AboutContent
    @Environment(\.colorScheme) private var scheme

    public init(_ content: AboutContent) { self.content = content }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(content.banners.indices, id: \.self) { i in
                let banner = content.banners[i]
                AboutPictureView(picture: banner.picture, width: Self.width, url: banner.url, label: banner.label)
                    .background(banner.background)
            }
            VStack(spacing: 18) {
                VStack(spacing: 2) {
                    Text(content.version.text)
                    if let beta = content.version.betaText { Text(beta).foregroundColor(.secondary) }
                    lines(content.notes)
                }
                ForEach(content.badges.indices, id: \.self) { i in
                    let badge = content.badges[i]
                    AboutPictureView(picture: badge.picture, width: badge.width, url: badge.url, label: badge.label)
                }
                VStack(spacing: 4) {
                    AboutLineView(line: content.copyright, heart: heart)
                    VStack(spacing: 0) { lines(content.closing) }
                }
            }
            .font(.system(size: 11))
            .multilineTextAlignment(.center)
            .padding(.vertical, 20)
            .padding(.horizontal, 12)
        }
        .frame(width: Self.width)
        .fixedSize()
        .background(Color(nsColor: .windowBackgroundColor))
        .background(AboutWindowSetup())
        .modifier(HiddenTitle())
    }

    private func lines(_ lines: [AboutLine]) -> some View {
        ForEach(lines.indices, id: \.self) { AboutLineView(line: lines[$0], heart: heart) }
    }

    private var heart: Color {
        scheme == .dark ? Color(red: 0xA4 / 255.0, green: 0xAC / 255.0, blue: 0x96 / 255.0)
                        : Color(red: 0x59 / 255.0, green: 0x61 / 255.0, blue: 0x4B / 255.0)
    }
}

/// A banner or badge. With a link it opens in the browser, but only while the window is active.
private struct AboutPictureView: View {
    let picture: AboutPicture
    let width: CGFloat
    let url: URL?
    let label: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if let image = picture.image(dark: scheme == .dark) {
            let shown = Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width)
            if let url {
                Button { NSWorkspace.shared.open(url) } label: { shown }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                    .accessibilityLabel(label)
                    .accessibilityHint("Opens in your browser")
                    .allowsHitTesting(activeState != .inactive)
            } else {
                shown.accessibilityLabel(label)
            }
        }
    }
}

private struct AboutLineView: View {
    let line: AboutLine
    let heart: Color
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if line.contains(where: \.isLink) {
            HStack(spacing: 0) {
                ForEach(line.indices, id: \.self) { i in
                    if case .link(let title, let url) = line[i] {
                        Link(title, destination: url).allowsHitTesting(activeState != .inactive)
                    } else {
                        text(line[i])
                    }
                }
            }
        } else {
            line.reduce(Text(verbatim: "")) { $0 + text($1) }
        }
    }

    private func text(_ part: AboutPart) -> Text {
        switch part {
        case .text(let s), .link(let s, _): return Text(verbatim: s)
        case .dimmed(let s): return Text(verbatim: s).foregroundColor(.secondary)
        case .heart: return Text(verbatim: "♥").foregroundColor(heart)
        }
    }
}

/// No title text in the title bar. The window keeps its title for the Window menu and VoiceOver.
private struct HiddenTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.toolbar(removing: .title)
        } else {
            content // AboutWindowSetup hides it
        }
    }
}

/// Fixed size, only the close button works.
private struct AboutWindowSetup: NSViewRepresentable {
    final class SetupView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.apply() }
        }

        private func apply() {
            guard let window else { return }
            window.titleVisibility = .hidden
            window.styleMask.remove(.resizable)
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            let size = window.contentRect(forFrameRect: window.frame).size
            window.contentMinSize = size
            window.contentMaxSize = size
        }
    }

    func makeNSView(context: Context) -> NSView { SetupView() }
    func updateNSView(_ view: NSView, context: Context) {}
}
