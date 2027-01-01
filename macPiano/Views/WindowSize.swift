import SwiftUI
import AppKit

/// The main window's sizes, in one place (the tests use them too). Height: title bar 32 + content 357 = 389 pt.
enum WindowSize {
    static let defaultWidth: CGFloat = 1580
    static let minWidth: CGFloat = 1430
    /// Every control still has its full size at this width. The minimum goes down to it on screens narrower than 1430 pt.
    static let smallestWidth: CGFloat = 1210
    static let height: CGFloat = 357

    /// The narrowest the window may get on a screen with this much usable width.
    static func minWidth(onScreen usable: CGFloat?) -> CGFloat {
        guard let usable else { return minWidth }
        return min(minWidth, max(smallestWidth, usable))
    }

    /// The width of a new window.
    static func defaultWidth(onScreen usable: CGFloat?) -> CGFloat {
        guard let usable else { return defaultWidth }
        return min(defaultWidth, max(smallestWidth, usable))
    }

    /// The window inside the usable part of its screen: not wider than it, and not past its sides.
    static func fitted(_ frame: NSRect, in usable: NSRect) -> NSRect {
        var f = frame
        f.size.width = min(f.width, max(smallestWidth, usable.width))
        f.origin.x = max(usable.minX, min(f.minX, usable.maxX - f.width))
        return f
    }
}

/// Keeps the minimum width right for the screen the window is on.
struct WindowSizeModifier: ViewModifier {
    @State private var minWidth = WindowSize.minWidth(onScreen: NSScreen.main?.visibleFrame.width)

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minWidth)
            .background(ScreenWatcher { minWidth = WindowSize.minWidth(onScreen: $0.visibleFrame.width) })
    }
}

private struct ScreenWatcher: NSViewRepresentable {
    let changed: (NSScreen) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher(changed) }
    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        private let changed: (NSScreen) -> Void
        private var observers: [NSObjectProtocol] = []

        init(_ changed: @escaping (NSScreen) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }

        override func viewDidMoveToWindow() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            let center = NotificationCenter.default
            // Another screen, for example by dragging: only the minimum changes, the size is up to the user.
            observers.append(center.addObserver(forName: NSWindow.didChangeScreenNotification, object: window, queue: .main) { [weak self] _ in self?.update(fit: false) })
            // A screen was unplugged or its resolution changed: the window may be too wide now.
            observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.update(fit: true) })
            DispatchQueue.main.async { [weak self] in self?.update(fit: true) }
        }

        private func update(fit: Bool) {
            guard let window, let screen = window.screen ?? NSScreen.main else { return }
            changed(screen)
            guard fit, !window.styleMask.contains(.fullScreen) else { return }
            // After SwiftUI has applied the new minimum.
            DispatchQueue.main.async {
                let frame = WindowSize.fitted(window.frame, in: screen.visibleFrame)
                if frame != window.frame { window.setFrame(frame, display: true) }
            }
        }
    }
}
