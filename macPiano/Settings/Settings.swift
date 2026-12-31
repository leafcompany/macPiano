import SwiftUI
import CoreAudio

struct AudioOutputDevice: Identifiable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

struct MIDIInputInfo: Identifiable {
    let id: Int
    let name: String
}

// Everything in the Settings window. Each value is saved to UserDefaults as soon as it changes.
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    // Keyboard and pedal
    @Published var defaultVelocity = 100 { didSet { d.set(defaultVelocity, forKey: "s.defaultVelocity") } }
    @Published var velocityStep = 10 { didSet { d.set(velocityStep, forKey: "s.velocityStep") } }
    @Published var bendSpeed = BendSpeed.standard { didSet { d.set(bendSpeed, forKey: "s.bendSpeed") } }
    @Published var bendStyle = BendStyle.automatic { didSet { d.set(bendStyle.rawValue, forKey: BendStyle.key) } }
    @Published var sustainKey = 0 { didSet { d.set(sustainKey, forKey: "s.sustainKey") } }
    @Published var octaveRange = 4 { didSet { d.set(octaveRange, forKey: "s.octaveRange") } }
    @Published var keyboardRange = KeyboardRange.default.rawValue { didSet { d.set(keyboardRange, forKey: "s.keyboardRange") } }   // KeyboardRange: 0 = 112 keys + extra (default), 1 = 88 keys + extra

    // Tuning
    @Published var transpose = 0 { didSet { d.set(transpose, forKey: "s.transpose") } }
    @Published var accidentals = 0 { didSet { d.set(accidentals, forKey: "s.accidentals") } }   // 0 = flats, 1 = sharps
    @Published var a4 = 440.0 { didSet { d.set(a4, forKey: "s.a4") } }

    // Appearance
    @Published var keyLetters = KeyLetters.both.rawValue { didSet { d.set(keyLetters, forKey: "s.keyLetters") } }   // KeyLetters: 0 off, 1 mouse only, 2 touch only, 3 both (replaces the old on/off s.showKeyLabels)
    @Published var middleC = 3 { didSet { d.set(middleC, forKey: "s.middleC") } }
    @Published var showChord = true { didSet { d.set(showChord, forKey: "s.showChord") } }
    @Published var major7Style = 0 { didSet { d.set(major7Style, forKey: "s.major7Style") } }
    @Published var appearance = 0 { didSet { d.set(appearance, forKey: "s.appearance") } }
    @Published var mouseVelocityByPosition = true { didSet { d.set(mouseVelocityByPosition, forKey: "s.mouseVelocity") } }

    // Audio and MIDI
    @Published var midiChannel = 0 { didSet { d.set(midiChannel, forKey: "s.midiChannel") } }
    @Published var ignoreProgramChange = false { didSet { d.set(ignoreProgramChange, forKey: "s.ignoreProgramChange") } }
    @Published var maxRecents = 10 { didSet { d.set(maxRecents, forKey: "s.maxRecents") } }
    @Published var outputDeviceUID = "" { didSet { d.set(outputDeviceUID, forKey: "s.outputDeviceUID") } }
    @Published var midiDisabled: [Int] = [] { didSet { d.set(midiDisabled, forKey: "s.midiDisabled") } }
    @Published var hideMIDIStatus = true { didSet { d.set(hideMIDIStatus, forKey: AppSettings.hideMIDIStatusKey) } }   // the MIDI device line under the keyboard
    static let hideMIDIStatusKey = "s.hideMIDIStatus"
    // Hidden by default. Until 1.1.0 beta 4 it was an experimental switch: a choice made there still counts.
    static func hidesMIDIStatus(in u: UserDefaults) -> Bool {
        for key in [hideMIDIStatusKey, "x.hideMIDIStatus"] where u.object(forKey: key) != nil { return u.bool(forKey: key) }
        return true
    }
    // Touch Mode (macOS 27 direct touch): physically sized keys. touchPrompt: 0 = never asked, 1 = turned on, 2 = "Not Now".
    @Published var touchMode = false { didSet { d.set(touchMode, forKey: "s.touchMode") } }
    @Published var touchKeySize = TouchKeySize.default.rawValue { didSet { d.set(touchKeySize, forKey: "s.touchKeySize") } }   // 0 small, 1 medium, 2 large
    @Published var touchScroll = true { didSet { d.set(touchScroll, forKey: "s.touchScroll") } }   // Touch Mode: scroll lock switch (on = one or two fingers scroll the keyboard)
    @Published var modeSwitch = ModeSwitchPolicy.ask.rawValue { didSet { d.set(modeSwitch, forKey: "s.modeSwitch") } }   // ModeSwitchPolicy: 0 ask, 1 switch automatically, 2 don't switch
    var modeSwitchPolicy: ModeSwitchPolicy { ModeSwitchPolicy(rawValue: modeSwitch) ?? .ask }
    @Published var touchPrompt = 0 { didSet { d.set(touchPrompt, forKey: "s.touchPrompt") } }
    @Published var scaleID = "" { didSet { d.set(scaleID, forKey: "s.scale") } }   // "" = Off

    init() {
        let u = UserDefaults.standard
        if let v = u.object(forKey: "s.defaultVelocity") as? Int { defaultVelocity = v }
        if let v = u.object(forKey: "s.velocityStep") as? Int { velocityStep = v }
        if let v = u.object(forKey: "s.bendSpeed") as? Double { bendSpeed = BendSpeed.nearest(v) }
        if let v = u.object(forKey: BendStyle.key) as? Int { bendStyle = BendStyle(rawValue: v) ?? .automatic }
        ["x.guitarBends", "x.guitarBendStyle", "x.pianoStereo", "x.highStrings", "x.stereoVibrato"].forEach { u.removeObject(forKey: $0) }   // switches of builds 349, 397 and 409
        if let v = u.object(forKey: "s.sustainKey") as? Int { sustainKey = v }
        if let v = u.object(forKey: "s.octaveRange") as? Int { octaveRange = v }
        if let v = u.object(forKey: "s.keyboardRange") as? Int, KeyboardRange(rawValue: v) != nil { keyboardRange = v }
        if let v = u.object(forKey: "s.transpose") as? Int { transpose = v }
        if let v = u.object(forKey: "s.accidentals") as? Int { accidentals = v == 1 ? 1 : 0 }
        if let v = u.object(forKey: "s.a4") as? Double { a4 = v }
        if let v = u.object(forKey: "s.keyLetters") as? Int, KeyLetters(rawValue: v) != nil {
            keyLetters = v
        } else {
            keyLetters = KeyLetters.migrated(legacyShowLabels: u.object(forKey: "s.showKeyLabels") == nil ? nil : u.bool(forKey: "s.showKeyLabels")).rawValue
            u.set(keyLetters, forKey: "s.keyLetters")
        }
        if let v = u.object(forKey: "s.modeSwitch") as? Int, ModeSwitchPolicy(rawValue: v) != nil { modeSwitch = v }
        if let v = u.object(forKey: "s.middleC") as? Int { middleC = v }
        if u.object(forKey: "s.showChord") != nil { showChord = u.bool(forKey: "s.showChord") }
        if let v = u.object(forKey: "s.major7Style") as? Int { major7Style = v }
        if let v = u.object(forKey: "s.appearance") as? Int { appearance = v }
        if u.object(forKey: "s.mouseVelocity") != nil { mouseVelocityByPosition = u.bool(forKey: "s.mouseVelocity") }
        if let v = u.object(forKey: "s.midiChannel") as? Int { midiChannel = v }
        if u.object(forKey: "s.ignoreProgramChange") != nil { ignoreProgramChange = u.bool(forKey: "s.ignoreProgramChange") }
        hideMIDIStatus = AppSettings.hidesMIDIStatus(in: u)
        if let v = u.object(forKey: "s.maxRecents") as? Int { maxRecents = v }
        if let v = u.string(forKey: "s.outputDeviceUID") { outputDeviceUID = v }
        if let v = u.array(forKey: "s.midiDisabled") as? [Int] { midiDisabled = v }
        if u.object(forKey: "s.touchMode") != nil { touchMode = u.bool(forKey: "s.touchMode") }
        if u.object(forKey: "s.touchScroll") != nil { touchScroll = u.bool(forKey: "s.touchScroll") }
        if let v = u.object(forKey: "s.touchPrompt") as? Int { touchPrompt = v }
        if let v = u.object(forKey: "s.touchKeySize") as? Int, TouchKeySize(rawValue: v) != nil { touchKeySize = v }
        if let v = u.string(forKey: "s.scale"), Scale.find(v) != nil { scaleID = v }
    }
}

struct SettingsView: View {
    @ObservedObject var piano: PianoEngine
    @ObservedObject var settings: AppSettings
    @ObservedObject private var flags = ExperimentalFlags.shared
    @ObservedObject private var keyboards = KeyboardTypes.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @Environment(\.openWindow) private var openWindow
    @State private var showExperimental = ExperimentalFlags.shared.unlocked
    @State private var settingsWindow: NSWindow?
    @State private var pickedKeyboard: String?

    // The keyboard picked in the list; until then (or if it was disconnected) the one played last.
    private var keyboardID: String {
        return keyboards.connected.first { $0.id == pickedKeyboard }?.id ?? keyboards.activeID
    }

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gearshape") }
            keyboardTab.tabItem { Label("Keyboard", systemImage: "keyboard") }
            tuningTab.tabItem { Label("Tuning", systemImage: "tuningfork") }
            appearanceTab.tabItem { Label("Appearance", systemImage: "paintbrush") }
            // Hidden until the About window has been opened once; appears live if Settings is already open.
            if showExperimental {
                experimentalTab.tabItem { Label("Flags", systemImage: SymbolCatalog.experimentalTabSymbol) }
            }
        }
        .frame(width: 540, height: 440)
        .background(WindowReader { settingsWindow = $0 })
        // Add the Experimental tab only while the Settings window is on screen: a tab added to a window that is
        // closed shows as an empty toolbar square until relaunch. A closed window picks it up when it is shown again.
        .onReceive(flags.$unlocked) { if $0, settingsWindow?.isVisible == true { showExperimental = true } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let w = note.object as? NSWindow, w === settingsWindow { showExperimental = flags.unlocked }
        }
        .onAppear { piano.refreshOutputDevices() }
    }

    private var generalTab: some View {
        Form {
            Section("Updates") {
                Picker("Check for updates", selection: $updates.frequency) {
                    ForEach(UpdateFrequency.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section("Output") {
                Picker("Output device", selection: $settings.outputDeviceUID) {
                    Text("System default").tag("")
                    ForEach(piano.outputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }
            }
            Section("MIDI input") {
                if piano.midiDevices.isEmpty {
                    Text("No MIDI devices found. Plug in a keyboard and it will appear here.")
                        .foregroundColor(.secondary)
                }
                ForEach(piano.midiDevices) { dev in
                    Toggle(dev.name, isOn: Binding(get: { !settings.midiDisabled.contains(dev.id) }, set: { on in
                        var list = settings.midiDisabled.filter { $0 != dev.id }
                        if !on { list.append(dev.id) }
                        settings.midiDisabled = list
                    }))
                }
                Picker("Channel", selection: $settings.midiChannel) {
                    Text("All channels").tag(0)
                    ForEach(1..<17) { ch in
                        Text("Channel " + String(ch)).tag(ch)
                    }
                }
                Toggle("Ignore program change messages", isOn: $settings.ignoreProgramChange)
                Toggle("Hide MIDI status", isOn: $settings.hideMIDIStatus)
                Text("Hides the MIDI device line under the keyboard.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Section("Soundfonts") {
                Stepper(value: $settings.maxRecents, in: 3...20) {
                    Text("Remember the last " + String(settings.maxRecents) + " soundfonts")
                }
                Button("Clear recent soundfonts") { piano.clearRecents() }
            }
        }
        .formStyle(.grouped)
    }

    private var keyboardTab: some View {
        Form {
            Section("Velocity") {
                Slider(value: Binding(get: { Double(settings.defaultVelocity) }, set: { settings.defaultVelocity = Int($0.rounded()) }), in: 1...127) {
                    Text("Default velocity: " + String(settings.defaultVelocity))
                }
                Toggle("Mouse velocity follows where you click the key", isOn: $settings.mouseVelocityByPosition)
                Text("Click near the front of a key for louder notes, near the back for softer ones. Off uses the velocity slider.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Stepper(value: $settings.velocityStep, in: 1...30) {
                    Text("C / V change velocity by " + String(settings.velocityStep))
                }
            }
            Section("Pitch bend") {
                Picker("Bend range", selection: Binding(get: { piano.bendRange }, set: { piano.setBendRange($0) })) {
                    Text(PianoEngine.pm + "1 semitone").tag(1)
                    Text(PianoEngine.pm + "2 semitones").tag(2)
                }
                .pickerStyle(.segmented)
                Text("Applies to the slider, the 1 / 2 keys and a MIDI pitch wheel.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                BendStylePicker(style: $settings.bendStyle)
                Slider(value: Binding(get: { Double(BendSpeed.section(settings.bendSpeed)) }, set: { settings.bendSpeed = BendSpeed.sections[min(7, max(0, Int($0.rounded())))] }), in: 0...7, step: 1) {
                    Text("Bend speed (1 / 2)")
                } minimumValueLabel: {
                    Text("Slow")
                } maximumValueLabel: {
                    Text("Fast")
                }
            }
            Section("Sustain pedal") {
                Picker("Sustain key", selection: $settings.sustainKey) {
                    Text("Space or Tab").tag(0)
                    Text("Space only").tag(1)
                    Text("Tab only").tag(2)
                }
            }
            Section("Octaves") {
                Picker("Octave shift limit", selection: $settings.octaveRange) {
                    ForEach(1..<5) { n in
                        Text(PianoEngine.pm + String(n) + (n == 1 ? " octave" : " octaves")).tag(n)
                    }
                }
                Picker("Keyboard range", selection: $settings.keyboardRange) {
                    ForEach(KeyboardRange.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                Text("The five lowest white keys are extra keys, drawn dark like the extra bass keys of some grand pianos.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if TouchMode.isSupported() {
                Section("Touch") {
                    Toggle("Touch Mode", isOn: Binding(get: { settings.touchMode }, set: { settings.touchMode = $0; settings.touchPrompt = $0 ? 1 : 2 }))
                    Picker("When the other input is used", selection: $settings.modeSwitch) {
                        ForEach(ModeSwitchPolicy.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("Touch key size", selection: $settings.touchKeySize) {
                        ForEach(TouchKeySize.allCases, id: \.rawValue) { size in
                            Text(size.title + " (" + String(Int(size.whiteMM)) + " mm)").tag(size.rawValue)
                        }
                    }
                    Text("Built for macOS 27 touch. Works on MacBook Pro with PROLED XDR and on iPad with Sidecar.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Section("Computer keyboard") {
                LabeledContent("Keyboard") {
                    HStack(spacing: 8) {
                        Picker("Keyboard", selection: Binding(get: { keyboardID }, set: { pickedKeyboard = $0 })) {
                            ForEach(keyboards.connected) { Text(keyboards.name(of: $0.id)).tag($0.id) }
                        }
                        .labelsHidden()
                        KeyboardNameButton(keyboards: keyboards, id: keyboardID)
                    }
                }
                Picker("Keyboard type", selection: Binding(get: { keyboards.choice(of: keyboardID) }, set: { keyboards.setChoice($0, of: keyboardID) })) {
                    Text("Automatic").tag(0)
                    ForEach(KeyboardType.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                Button("Identify Keyboard…") {
                    KeyboardSetup.shared.begin(keyboard: keyboardID, fromSettings: true)
                    openWindow(id: KeyboardSetup.windowID)
                }
                Text("ISO and JIS keyboards have extra keys that play more notes.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Section("Troubleshooting") {
                Button("Reset Input") { piano.panic() }
                Text("Stops every sounding note, releases the sustain pedal, re-centers pitch bend and clears any held keys. Use it if a note gets stuck. Also in the Help menu (Command-period).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var tuningTab: some View {
        Form {
            Section("Note names") {
                Picker("Accidentals", selection: $settings.accidentals) {
                    Text("Flats (E" + NoteNames.flat + ")").tag(0)
                    Text("Sharps (D" + NoteNames.sharp + ")").tag(1)
                }
                .pickerStyle(.segmented)
                Text("Used for the Key list, the root labels on the scale keyboard and the chord display. Transpose and Key are in the main window.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Section("Reference pitch") {
                Stepper(value: $settings.a4, in: 400...480, step: 0.5) {
                    Text("A4 = " + String(format: "%.1f", settings.a4) + " Hz")
                }
                HStack {
                    Button("415 Baroque") { settings.a4 = 415 }
                    Button("432") { settings.a4 = 432 }
                    Button("440 Standard") { settings.a4 = 440 }
                    Button("442 Orchestral") { settings.a4 = 442 }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        Form {
            Section("Theme") {
                Picker("Appearance", selection: $settings.appearance) {
                    Text("Follow system").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }
                .pickerStyle(.segmented)
            }
            Section("Keyboard display") {
                if TouchMode.isSupported() {
                    Picker("Computer-key letters on the keys", selection: $settings.keyLetters) {
                        ForEach(KeyLetters.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                } else {
                    Toggle("Computer-key letters on the keys", isOn: Binding(
                        get: { (KeyLetters(rawValue: settings.keyLetters) ?? .both).shows(touchMode: false) },
                        set: { settings.keyLetters = ($0 ? KeyLetters.both : .off).rawValue }))
                }
                Toggle("Show the chord you are playing", isOn: $settings.showChord)
                Picker("Major 7th symbol", selection: $settings.major7Style) {
                    Text("Triangle: C" + ChordNamer.delta + "7").tag(0)
                    Text("Letters: Cmaj7").tag(1)
                }
                Picker("Middle C is called", selection: $settings.middleC) {
                    Text("C3 (Logic, Yamaha)").tag(3)
                    Text("C4 (scientific pitch)").tag(4)
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
    }

    // The Flags tab (called Experimental until 1.1.0 beta 4): feature flags, grouped by category (plain headers).
    private var experimentalTab: some View {
        Form {
            Section {
                Text("Switches for trying things out. They may change or disappear in later versions.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(FlagCategory.allCases, id: \.rawValue) { category in
                let items = ExperimentalFlag.allCases.filter { $0.category == category }
                if !items.isEmpty {
                    Section {
                        ForEach(items, id: \.rawValue) { flag in
                            VStack(alignment: .leading, spacing: 2) {
                                Toggle(flag.title, isOn: Binding(get: { flags.isOn(flag) }, set: { flags.set(flag, $0) }))
                                    .disabled(!flag.isAvailable)
                                Text(flag.unavailableReason ?? flag.summary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                if flag == .logoSymbol && flags.isOn(.logoSymbol) { LogoSymbolPicker() }
                            }
                        }
                    } header: {
                        Text(category.title)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// Hands the hosting NSWindow of a SwiftUI view to a closure.
struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { onWindow(v.window) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(v.window) }
    }
}

// Experimental: choose the SF Symbol that replaces the logo: a categorized menu, or any symbol name typed in.
struct LogoSymbolPicker: View {
    @ObservedObject private var flags = ExperimentalFlags.shared
    @State private var typed = ""
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Menu {
                    ForEach(SymbolCatalog.categories) { category in
                        Menu(category.title) {
                            ForEach(category.symbols.filter(SymbolCatalog.isValid), id: \.self) { name in
                                Button { flags.setLogoSymbol(name); typed = ""; invalid = false } label: {
                                    Label(name, systemImage: name)
                                }
                            }
                        }
                    }
                } label: {
                    Label(flags.logoSymbolName, systemImage: flags.logoSymbolName)
                }
                .fixedSize()
                TextField("Symbol name", text: $typed, prompt: Text("Or type a symbol name"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit {
                        if flags.setLogoSymbol(typed) { typed = ""; invalid = false } else { invalid = !typed.isEmpty }
                    }
                    .onChange(of: typed) { _, _ in invalid = false }
            }
            if invalid {
                Text("There is no SF Symbol with that name.").font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.top, 4)
    }
}

// The pencil beside the keyboard picker: a small popover to change the name. An empty name is the default again.
private struct KeyboardNameButton: View {
    @ObservedObject var keyboards: KeyboardTypes
    let id: String
    @State private var editing: String?      // id of the keyboard whose name is being edited
    @State private var text = ""

    var body: some View {
        Button {
            text = keyboards.name(of: id)
            editing = id
        } label: { Image(systemName: "pencil") }
        .accessibilityLabel("Edit keyboard name")
        .help("Edit Name")
        .disabled(!keyboards.canRename(id))
        .popover(isPresented: Binding(get: { editing != nil }, set: { if !$0 { save() } }), arrowEdge: .bottom) { editor }
    }
    private var editor: some View {
        TextField("Name", text: $text, prompt: Text(keyboards.defaultName(of: editing ?? id)))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: 220)
            .padding(12)
            .onSubmit { save() }
    }
    private func save() {
        if let id = editing { keyboards.rename(id, to: text) }
        editing = nil
    }
}

// Every style with its description, so you can compare them without opening a menu.
struct BendStylePicker: View {
    @Binding var style: BendStyle

    var body: some View {
        Picker("Bend style", selection: $style) {
            ForEach(BendStyle.allCases, id: \.rawValue) { s in
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).fontWeight(.semibold)
                    Text(s.summary).font(.caption).foregroundColor(.secondary)
                }
                .padding(.bottom, 4)
                .tag(s)
            }
        }
        .pickerStyle(.radioGroup)
    }
}
