import SwiftUI
import AppKit

// Runs the Identify Your Keyboard window: listens for the key, saves the answer.
final class KeyboardSetup: ObservableObject {
    static let shared = KeyboardSetup()
    static let windowID = "identify-keyboard"

    @Published var state = KeyboardIdentification()
    @Published private(set) var fromSettings = false
    private var startNumber = 0      // the keyboard the window was opened for
    private var number = 0           // the keyboard the key was pressed on
    private var open = false
    private var answered = false
    private weak var window: NSWindow?
    private var monitor: Any?
    private var closeObserver: Any?
    private let keyboards = KeyboardTypes.shared

    // Call right before opening the window.
    func begin(fromSettings: Bool) {
        if open { return }                    // already on screen: opening it again only brings it forward
        self.fromSettings = fromSettings
        startNumber = keyboards.number
        number = startNumber
        answered = false
        state = KeyboardIdentification()
    }

    func attach(_ w: NSWindow) {
        guard !open || window !== w else { return }
        detach()
        window = w
        open = true
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
            self?.closed()
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, let w = self.window, event.window === w else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func detach() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        if let o = closeObserver { NotificationCenter.default.removeObserver(o) }
        monitor = nil
        closeObserver = nil
        open = false
    }

    private func closed() {
        if !answered { keyboards.dismiss(number: startNumber) }
        detach()
    }

    // True = the key press ends here.
    private func handle(_ event: NSEvent) -> Bool {
        if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return false }
        if event.isARepeat { return true }
        if event.keyCode == 53 { window?.close(); return true }     // Esc
        guard state.listens else { return false }
        // Keyboard navigation: Tab moves between the buttons, Space presses one.
        if NSApp.isFullKeyboardAccessEnabled, event.keyCode == 48 || event.keyCode == 49 { return false }
        number = event.cgEvent.map { Int($0.getIntegerValueField(.keyboardEventKeyboardType)) } ?? number
        state.press(event.keyCode, japanese: KeyboardType.inputSourceIsJapanese)
        return true
    }

    func chooseManually() { state.chooseManually(current: keyboards.current) }
    func back() { state.back() }
    func notNow() { window?.close() }
    func done() {
        answered = true
        if number != startNumber, KeyboardType.detect(startNumber) == nil { keyboards.identify(state.selection, number: startNumber) }
        keyboards.identify(state.selection, number: number, isoKey: state.isoKey)
        window?.close()
    }
}

// Liz's design: Figma macPiano, page "Identify your Keyboard". Window 538 x 441 pt with the title bar.
struct KeyboardSetupView: View {
    @ObservedObject var setup: KeyboardSetup

    private var step: KeyboardIdentification.Step { setup.state.step }

    private var heading: String {
        switch step {
        case .press: return "Identifying Your Keyboard"
        case .retry: return "That Key Didn't Work"
        case .confirm: return "Is This Your Keyboard?"
        case .choose: return "Select the Keyboard Type"
        }
    }
    private var paragraphs: [String] {
        switch step {
        case .press, .retry:
            let press = "Press the key just to the right of Shift, on the left side of your keyboard."
            return [setup.fromSettings ? press : "macPiano couldn't identify your keyboard. " + press,
                    "Some keyboards have extra keys. This lets macPiano use yours to play more notes."]
        case .confirm: return ["If this isn't the correct type, select another one and click Done."]
        case .choose: return ["Select your keyboard type and click Done."]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if setup.state.listens {
                    ShiftKeysPicture()
                } else {
                    Image(systemName: "keyboard")
                        .font(.system(size: 78, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(height: 193)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(heading)
                    .font(.setupText(16, .bold))
                    .frame(height: 22)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(paragraphs, id: \.self) { SetupParagraph(text: $0) }
                }
                if !setup.state.listens { typePicker }
            }
            .frame(width: 389, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: 16) {
                if setup.state.listens {
                    SetupButton(title: "Not Now", width: 128) { setup.notNow() }
                    SetupButton(title: "Choose Manually…", width: 164) { setup.chooseManually() }
                } else {
                    SetupButton(title: "Back", width: 128) { setup.back() }
                    SetupButton(title: "Done", width: 128, prominent: true) { setup.done() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding([.horizontal, .bottom], 20)
        .frame(width: 538, height: 441 - 32)     // 32 = title bar
        .background(KeyboardSetupWindow(setup: setup))
        .onChange(of: step) { _, _ in
            AccessibilityNotification.Announcement(([heading] + paragraphs).joined(separator: ". ")).post()
        }
    }

    private var typePicker: some View {
        Picker("Keyboard type", selection: $setup.state.selection) {
            ForEach(setup.state.order, id: \.self) { type in
                (Text(type.title + "  ") + Text(type.regions).foregroundColor(.secondary))
                    .font(.system(size: 13, weight: .medium))
                    .frame(height: 18)     // rows 24 pt apart
                    .tag(type)
            }
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
    }
}

private struct SetupParagraph: View {
    let text: String
    var body: some View {
        let t = Text(text).font(.setupText(13, .medium)).fixedSize(horizontal: false, vertical: true)
        if #available(macOS 26, *) { t.lineHeight(.exact(points: 15)) } else { t }
    }
}

// Native capsule buttons, 36 pt high: Liquid Glass on macOS 26 and later, the standard large ones before that.
private struct SetupButton: View {
    let title: String
    let width: CGFloat
    var prominent = false
    let action: () -> Void

    var body: some View {
        if #available(macOS 26, *) {
            let b = Button(action: action) { label }
                .buttonSizing(.flexible)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
            Group {
                if prominent { b.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction) } else { b.buttonStyle(.glass) }
            }
            .frame(width: width, height: 36)
        } else {
            let b = Button(action: action) { label.frame(width: width - 28) }.controlSize(.large)
            if prominent { b.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction) } else { b.buttonStyle(.bordered) }
        }
    }
    private var label: some View { Text(title).font(.system(size: 13, weight: .medium)) }
}

// Shift and the key next to it, with a wiggling arrow. Black keys in light mode, white keys in dark mode.
struct ShiftKeysPicture: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 12) {
            PictureKey(width: 162, dark: dark)
                .overlay(alignment: .topLeading) {
                    Image(systemName: "shift")
                        .font(.system(size: 17))
                        .foregroundStyle(dark ? Color(hex: 0x9C9DA1) : .white)
                        .shadow(color: .white.opacity(dark ? 0 : 0.2), radius: 5)
                        .frame(width: 22, height: 22)
                        .offset(x: 9.5, y: 29.72)
                }
            PictureKey(width: 64, dark: dark)
                .overlay(alignment: .top) {
                    Image(systemName: "arrowshape.down.fill")
                        .font(.system(size: 47, weight: .thin))
                        .foregroundStyle(Color.accentColor)
                        .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.5)).speed(0.5), isActive: !reduceMotion)
                        .fixedSize()
                        .frame(height: 0)
                        .offset(y: -11.15)
                }
        }
    }
}

private struct PictureKey: View {
    let width: CGFloat
    let dark: Bool
    private let shape = RoundedRectangle(cornerRadius: 10)

    var body: some View {
        // The gradient's ellipse is half the key wide and the whole key high, centered on the top edge.
        RadialGradient(colors: dark ? [Color(hex: 0xD6D7DB), Color(hex: 0xF7F8FC)] : [Color(hex: 0x0F0F0F), Color(hex: 0x1E1E1E)],
                       center: .top, startRadius: 0, endRadius: 60)
            .frame(width: 120, height: 60)
            .scaleEffect(x: width / 120)
            .frame(width: width, height: 60)
            .overlay { inner(.white, dark ? 0.18 : 0.08, y: 2, blur: 7, spread: 2) }
            .overlay { inner(.white, dark ? 0.11 : 0.05, y: 2, blur: 3, spread: 1) }
            .overlay { inner(.white, dark ? 0.20 : 0.15, y: 1, blur: 1, spread: 0) }
            .overlay { inner(.black, dark ? 0.10 : 0.45, y: 0, blur: 1, spread: 0.5) }
            .overlay { inner(.black, dark ? 0.08 : 0.55, y: -1, blur: 1, spread: 0) }
            .clipShape(shape)
            .background(shape.fill(dark ? Color(hex: 0xA3A3A3) : .black.opacity(0.92)).offset(y: 4))
    }

    // Figma's inner shadow: everything outside the shrunken, moved shape, blurred (Figma blur = 2 x SwiftUI radius).
    private func inner(_ color: Color, _ opacity: Double, y: CGFloat, blur: CGFloat, spread: CGFloat) -> some View {
        Rectangle().fill(color)
            .padding(-20)
            .overlay {
                RoundedRectangle(cornerRadius: 10 - spread).fill(.black).padding(spread).offset(y: y).blendMode(.destinationOut)
            }
            .compositingGroup()
            .blur(radius: blur / 2)
            .opacity(opacity)
    }
}

private extension Font {
    // The design uses the Display cut of the system font, which is a little narrower than the one macOS picks at small sizes.
    static func setupText(_ size: CGFloat, _ weight: NSFont.Weight) -> Font {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let display = base.fontDescriptor.addingAttributes([NSFontDescriptor.AttributeName(rawValue: kCTFontOpticalSizeAttribute as String): 28])
        return Font(NSFont(descriptor: display, size: size) ?? base)
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

// Fixed size, only the close button works, a line under the title bar.
private struct KeyboardSetupWindow: NSViewRepresentable {
    let setup: KeyboardSetup
    final class V: NSView {
        var setup: KeyboardSetup?
        private var observer: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
            guard let w = window else { return }
            apply()
            // SwiftUI keeps the window after it is closed: attach again each time it comes back.
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in self?.apply() }
        }
        func apply() {
            guard let w = window else { return }
            w.styleMask.remove([.resizable, .miniaturizable])
            w.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            w.standardWindowButton(.zoomButton)?.isEnabled = false
            w.titlebarSeparatorStyle = .line
            w.isRestorable = false
            setup?.attach(w)
        }
        deinit { if let o = observer { NotificationCenter.default.removeObserver(o) } }
    }
    func makeNSView(context: Context) -> NSView { let v = V(); v.setup = setup; return v }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
