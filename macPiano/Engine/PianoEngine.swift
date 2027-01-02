import SwiftUI
import AVFoundation
import CoreMIDI
import AppKit
import UniformTypeIdentifiers
import Combine
import CoreAudio

// MARK: - Engine: audio, keyboard, MIDI

final class PianoEngine: ObservableObject {
    static let appleGM = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    static let gmNames: [String] = ("Acoustic Grand Piano,Bright Acoustic Piano,Electric Grand Piano,Honky-tonk Piano,Electric Piano 1,Electric Piano 2,Harpsichord,Clavinet,Celesta,Glockenspiel,Music Box,Vibraphone,Marimba,Xylophone,Tubular Bells,Dulcimer,Drawbar Organ,Percussive Organ,Rock Organ,Church Organ,Reed Organ,Accordion,Harmonica,Tango Accordion,Nylon Guitar,Steel Guitar,Jazz Guitar,Clean Guitar,Muted Guitar,Overdriven Guitar,Distortion Guitar,Guitar Harmonics,Acoustic Bass,Fingered Bass,Picked Bass,Fretless Bass,Slap Bass 1,Slap Bass 2,Synth Bass 1,Synth Bass 2,Violin,Viola,Cello,Contrabass,Tremolo Strings,Pizzicato Strings,Orchestral Harp,Timpani,String Ensemble 1,String Ensemble 2,Synth Strings 1,Synth Strings 2,Choir Aahs,Voice Oohs,Synth Voice,Orchestra Hit,Trumpet,Trombone,Tuba,Muted Trumpet,French Horn,Brass Section,Synth Brass 1,Synth Brass 2,Soprano Sax,Alto Sax,Tenor Sax,Baritone Sax,Oboe,English Horn,Bassoon,Clarinet,Piccolo,Flute,Recorder,Pan Flute,Blown Bottle,Shakuhachi,Whistle,Ocarina,Square Lead,Saw Lead,Calliope Lead,Chiff Lead,Charang Lead,Voice Lead,Fifths Lead,Bass and Lead,New Age Pad,Warm Pad,Polysynth Pad,Choir Pad,Bowed Pad,Metallic Pad,Halo Pad,Sweep Pad,Rain FX,Soundtrack FX,Crystal FX,Atmosphere FX,Brightness FX,Goblins FX,Echoes FX,Sci-Fi FX,Sitar,Banjo,Shamisen,Koto,Kalimba,Bagpipe,Fiddle,Shanai,Tinkle Bell,Agogo,Steel Drums,Woodblock,Taiko Drum,Melodic Tom,Synth Drum,Reverse Cymbal,Guitar Fret Noise,Breath Noise,Seashore,Bird Tweet,Telephone Ring,Helicopter,Applause,Gunshot").components(separatedBy: ",")

    static let appleGMPresets: [Preset] = gmNames.enumerated().map { item in
        Preset(id: item.offset, title: String(item.offset + 1) + ". " + item.element, name: item.element, msb: 0x79, lsb: 0, program: item.offset)
    }

    static let pm = String(Character(UnicodeScalar(UInt8(0xB1))))

    static func noteName(_ n: Int, middleC: Int = 3, sharps: Bool = false) -> String {
        let octave = Int((Double(n) / 12).rounded(.down))
        return NoteNames.pitchClass(n, sharps: sharps) + String(octave - 5 + middleC)   // middleC 3 = Logic convention (60 = C3), 4 = scientific (60 = C4)
    }

    static let gmFamilies = ["Piano", "Chromatic Percussion", "Organ", "Guitar", "Bass", "Strings", "Ensemble", "Brass", "Reed", "Pipe", "Synth Lead", "Synth Pad", "Synth Effects", "Ethnic", "Percussive", "Sound Effects"]

    static func isBlack(_ n: Int) -> Bool {
        return [1, 3, 6, 8, 10].contains(n % 12)
    }

    // UMP message size in 32-bit words, indexed by message type
    private static let umpWords = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]

    // Published UI state
    @Published var octaveShift = 0
    let touchScroll = TouchScrollState()
    @Published var touchPointsPerMM: CGFloat? = nil   // physical scale of the window's screen (nil = unknown); used by Touch Mode
    let levels = LevelState()
    var velocity: Int {
        get { return levels.velocity }
        set { levels.velocity = newValue }
    }
    var volume: Double {
        get { return levels.volume }
        set { levels.volume = newValue }
    }
    // Pedal sources (lock, Space/Tab, mouse on the pill, MIDI CC64); down if any is down.
    @Published private(set) var pedal = PedalState() {
        didSet {
            guard pedal.isDown != oldValue.isDown else { return }
            if !pedal.isDown {
                noteState.chord.pedalUp()
                seats.pedalUp()
                pedalRinging = [false, false]
            }
            samplers.forEach { $0.sendController(64, withValue: pedal.isDown ? 127 : 0, onChannel: 0) }
        }
    }
    var sustainOn: Bool { pedal.isDown }
    let noteState = NoteState()
    var activeNotes: Set<Int> {
        get { return noteState.active }
        set { noteState.active = newValue }
    }
    @Published var presets: [Preset] = PianoEngine.appleGMPresets { didSet { generalMIDIBank = AutomaticBend.isGeneralMIDI(presets); updateVelocityLock() } }
    private var generalMIDIBank = true   // the loaded soundfont follows the General MIDI list (for Bend style > Automatic)
    @Published var presetIndex = 0 { didSet { updateVelocityLock() } }
    @Published var bendRange = 2
    @Published var soundFontName = "Apple GM (built in)"
    @Published var isLoading = false
    @Published var statusMessage = ""
    @Published var midiSources: [String] = []
    @Published var recentFonts: [String] = []
    @Published var outputDevices: [AudioOutputDevice] = []
    @Published var midiDevices: [MIDIInputInfo] = []
    let settings = AppSettings()
    private var cancellables = Set<AnyCancellable>()
    private var sounding: [Int: (pitch: Int, lane: Int, sampler: Int)] = [:]
    private var pedalRinging = [false, false]   // lanes with notes that only the pedal keeps sounding
    private var menuTracking = false

    let bend = BendState()
    private(set) var soundFontURL: URL? = nil

    let engine = AVAudioEngine()
    // Unit tests run inside macPiano and press its keys. Nothing of that may reach the speakers: the engine plays as
    // always, only its output is muted. Checked once, before the first engine starts.
    static let isSilent = NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    private func applyVolume() { engine.mainMixerNode.outputVolume = PianoEngine.isSilent ? 0 : Float(volume) }
    // Always pairs with the same sound, one for each lane (see BendLanes); the samples are shared in memory. The first pair plays
    // everything, the second the high strings of a piano (HighStrings). With a brass section each pair is one seat (BrassSeats).
    let samplers = (0..<2 * BrassSeats.count).map { _ in AVAudioUnitSampler() }
    enum ExtraPairs { case none, highStrings, brassSeats }
    private(set) var extraPairs = ExtraPairs.none   // what the other pairs are used for
    var highStrings: Bool { return extraPairs == .highStrings }
    private var extraSound: String?          // the sound they hold; only used on loadQueue
    private(set) var seats = BrassSeats()
    private let loadQueue = DispatchQueue(label: "macpiano.soundfont", qos: .userInitiated)
    private var heldKeys: [UInt16: Int] = [:]
    private var downKeys = Set<UInt16>()
    private var polledDown = Set<UInt16>()
    private var pressTracker = PolledPresses()   // tells real presses from stale key states (see KeyInputPolicy)
    private var ownedTicks = 0                   // poll readings in a row with macPiano owning the keyboard
    private var keyPollTimer: Timer?
    private let debugLog = UserDefaults.standard.bool(forKey: "debug")
    private var mouseNote: Int? = nil
    private var monitor: Any?
    private var mouseMonitor: Any?
    private var mouseDownInApp = false   // a mouse button went down in macPiano while it owned the keyboard, and is still held
    private var bendTimer: Timer?
    private var bendDisplay: CADisplayLink?
    private(set) var lanes = BendLanes()
    private var bendMotion = BendMotion()
    private var bendStepped: TimeInterval = 0
    private var lastRawBend = [8192, 8192]
    private var missingFont: String?   // the saved soundfont wasn't there at launch: its choice stays saved until another one is made
    private var midiClient = MIDIClientRef()
    private var midiPort = MIDIPortRef()

    var baseNote: Int { return 60 + 12 * octaveShift }
    var keyboardRange: KeyboardRange { return KeyboardRange(rawValue: settings.keyboardRange) ?? .default }
    var scale: Scale? { return Scale.find(settings.scaleID) }
    var sharps: Bool { return settings.accidentals == 1 }
    func noteName(_ n: Int) -> String { return PianoEngine.noteName(n, middleC: settings.middleC, sharps: sharps) }
    // Name of the note a key sounds as (transpose included): used for the C-key labels and the octave range text, e.g. E♭3 at +3.
    func soundingName(_ n: Int) -> String { return noteName(n + settings.transpose) }
    var chordName: String? { return chordName(of: noteState.chord.pitches) }
    func chordName(of pitches: Set<Int>) -> String? {
        return ChordNamer.name(notes: Array(pitches), major7Style: settings.major7Style, sharps: sharps)
    }
    // True when Touch Mode is on and this macOS supports it (macOS 27); the keys then come from the scrollable strip.
    var touchModeOn: Bool {
        return TouchMode.isOn(saved: settings.touchMode)
    }
    // The long strip of keys Touch Mode scrolls over (see KeyStrip).
    var touchStrip: [Int] { return KeyStrip.notes(scale: scale, range: keyboardRange) }
    // Octave label. Normally the range the computer keys play (A..' from the base C). In Touch Mode it is the range
    // of keys visible on screen, so label, letters and keys always agree.
    var octaveLabel: String {
        if touchModeOn, let r = touchScroll.state.visibleIndices {
            let strip = touchStrip
            if r.upperBound < strip.count {
                return soundingName(strip[r.lowerBound]) + " to " + soundingName(strip[r.upperBound])
            }
        }
        return soundingName(baseNote) + " to " + soundingName(keyboardRange.topNote(base: baseNote, scale: scale, extra: extraKeys))
    }
    // Scroll the Touch Mode keyboard so the keys the computer keyboard plays (letters) are at the left edge.
    func revealBase(animated: Bool = false) {
        let strip = touchStrip
        let index = KeyStrip.index(ofFirstAtOrAbove: baseNote, in: strip)
        if animated {
            withAnimation(.easeOut(duration: 0.2)) { touchScroll.state.reveal(index: index) }
        } else {
            touchScroll.state.reveal(index: index)
        }
    }
    // Called by the keyboard view when its width, the mode or the scale changes.
    private var touchStripKey = ""
    func configureTouchScroll(total: Int, visible: Int) {
        let key = settings.scaleID + "|" + String(touchModeOn)
        var st = touchScroll.state
        st.configure(total: total, visible: visible)
        let first = touchStripKey != key
        touchStripKey = key
        // The octave must not follow the intermediate positions here (a fresh strip starts at offset 0): reveal the
        // current base first, then take the octave from where the view ended up (the same unless the strip's end clamps).
        syncOctaveSuspended = true
        if st != touchScroll.state { touchScroll.state = st }
        if first { revealBase() }
        syncOctaveSuspended = false
        syncOctaveToScroll(touchScroll.state)
    }
    private var syncOctaveSuspended = false
    var displayStart: Int { return keyboardRange.displayStart(base: baseNote) }

    init() {
        let defaults = UserDefaults.standard
        bendRange = defaults.integer(forKey: "bendRange") == 1 ? 1 : 2
        recentFonts = defaults.stringArray(forKey: "recentFonts") ?? []
        velocity = settings.defaultVelocity
        var url: URL? = nil
        if let path = defaults.string(forKey: "soundFontPath"), FileManager.default.fileExists(atPath: path) {
            url = URL(fileURLWithPath: path)
        } else {
            missingFont = defaults.string(forKey: "soundFontPath")
        }
        var preferred: (Int, Int, Int)? = nil
        if missingFont == nil, defaults.object(forKey: "presetProgram") != nil {
            preferred = (defaults.integer(forKey: "presetMSB"), defaults.integer(forKey: "presetLSB"), defaults.integer(forKey: "presetProgram"))
        }
        setupAudio()
        openBank(url, preferred: preferred, atLaunch: true)
        setupMIDI()
        startKeyboardCapture()
        startKeyPolling()
        startFocusWatch()
        setupSettingsObservers()
        flagsObserver = ExperimentalFlags.shared.$values.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateVelocityLock()
                self?.applyExtras()
            }
        }
        updateVelocityLock()
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.panic(keepLock: true)   // switching apps must not drop the pedal lock
        }
    }

    // MARK: Audio

    private func setupAudio() {
        for sampler in samplers {
            engine.attach(sampler)
            engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        }
        applyVolume()
        startEngine()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.startEngine()
        }
    }

    // Runs at launch, after an output device switch and after every engine configuration change.
    private func startEngine() {
        let device = engine.outputNode.auAudioUnit.deviceID
        let previousBuffer = AudioLatency.lower(device)
        if engine.isRunning { return }
        do {
            do {
                try engine.start()
            } catch {
                guard let frames = previousBuffer else { throw error }
                AudioLatency.setBufferFrames(device, frames)   // the small buffer was not accepted: back to the default
                try engine.start()
            }
        } catch {
            statusMessage = "Audio engine error: " + error.localizedDescription
        }
    }

    func setVolume(_ v: Double) {
        volume = v
        applyVolume()
    }

    // MARK: Sound banks and presets

    private func performLoad(_ p: Preset, from url: URL, extras: SoundExtras?) -> (ok: Bool, message: String, pairs: ExtraPairs, stereo: Bool) {
        let attempts = [(p.msb, p.lsb), (0x79, 0), (0, 0)]
        var lastError = ""
        for (n, a) in attempts.enumerated() {
            do {
                let load = { (sampler: AVAudioUnitSampler) in
                    try sampler.loadSoundBankInstrument(at: url, program: UInt8(p.program), bankMSB: UInt8(a.0), bankLSB: UInt8(a.1))
                }
                let name = "\(url.path) \(a.0) \(a.1) \(p.program)"
                samplers[2...].forEach { $0.sendController(120, withValue: 0, onChannel: 0) }   // the old sound's notes end here, as in the others
                let brass = extras?.isBrass == true && loadSeats(load, name: name)
                for sampler in samplers[0..<2] {
                    try load(sampler)
                    if brass {
                        if let state = sampler.auAudioUnit.fullState.flatMap({ SamplerState.edit($0) { KeyPlaces.put(&$0, at: BrassSeats.pan(0)) } }) { sampler.auAudioUnit.fullState = state }
                    } else if let extras = extras, extras.stereo, !extras.isBrass, let state = sampler.auAudioUnit.fullState.flatMap({ SamplerState.edit($0, extras.spread) }) {
                        sampler.auAudioUnit.fullState = state
                    }
                }
                // An electric piano that already is stereo keeps its own sound, without the vibrato.
                var stereo = false
                if extras?.isElectric == true, let state = samplers[0].auAudioUnit.fullState { _ = SamplerState.edit(state) { stereo = PianoStereo.isStereo($0); return false } }
                let high = !brass && loadHighStrings(load, name: name, extras: extras)
                return (true, n == 0 ? "" : "Loaded using a fallback bank mapping", brass ? .brassSeats : (high ? .highStrings : .none), stereo)
            } catch {
                lastError = error.localizedDescription
            }
        }
        return (false, "Could not load " + url.lastPathComponent + ": " + lastError, .none, false)
    }

    // An acoustic piano also gets its high strings. They stay loaded for the next time: every change of a sampler's state
    // keeps a little memory, so only another piano loads them again.
    private func loadHighStrings(_ load: (AVAudioUnitSampler) throws -> Void, name: String, extras: SoundExtras?) -> Bool {
        guard let extras = extras, extras.ring else { return false }
        let wanted = "\(name) \(extras.stereo)"
        if wanted == extraSound { return true }
        extraSound = nil
        for sampler in samplers[2..<4] {
            guard (try? load(sampler)) != nil, let state = sampler.auAudioUnit.fullState.flatMap({ state in
                SamplerState.edit(state) { layers in
                    guard HighStrings.soften(&layers) else { return false }
                    _ = extras.spread(&layers)
                    return true
                }
            }) else { return false }
            sampler.auAudioUnit.fullState = state
        }
        extraSound = wanted
        return true
    }

    // Seats 2 to 4 of a brass section; they stay loaded in the same way. false: the sound already is stereo and stays as it is.
    private func loadSeats(_ load: (AVAudioUnitSampler) throws -> Void, name: String) -> Bool {
        let wanted = name + " seats"
        if wanted == extraSound { return true }
        extraSound = nil
        for (i, sampler) in samplers.enumerated().dropFirst(2) {
            guard (try? load(sampler)) != nil, let state = sampler.auAudioUnit.fullState.flatMap({ SamplerState.edit($0) { KeyPlaces.put(&$0, at: BrassSeats.pan(i / 2)) } }) else { return false }
            sampler.auAudioUnit.fullState = state
        }
        extraSound = wanted
        return true
    }

    // Opens a bank file (nil = built-in Apple GM), reads its preset list, loads one preset.
    func openBank(_ url: URL?, preferred: (Int, Int, Int)? = nil, atLaunch: Bool = false) {
        isLoading = true
        loadQueue.async { [weak self] in
            guard let self = self else { return }
            let target = url ?? PianoEngine.appleGM
            var list = url == nil ? PianoEngine.appleGMPresets : BankReader.presets(in: target)
            var message = ""
            if list.isEmpty {
                list = PianoEngine.appleGMPresets
                message = "Could not read preset names from this file; showing General MIDI numbers"
            }
            var index = 0
            if let p = preferred, let found = list.firstIndex(where: { $0.msb == p.0 && $0.lsb == p.1 && $0.program == p.2 }) {
                index = found
            }
            let extras = SoundExtras.of(list[index], builtIn: url == nil, generalMIDI: AutomaticBend.isGeneralMIDI(list))
            let result = self.performLoad(list[index], from: target, extras: extras)
            DispatchQueue.main.async {
                self.isLoading = false
                if result.ok {
                    self.extraPairs = result.pairs
                    self.seats.clear()
                    self.loadedExtras = extras
                    self.loadedStereo = result.stereo
                    self.noteState.chord.pedalUp()   // the old sound's ringing notes are gone
                    self.presets = list
                    self.presetIndex = index
                    self.soundFontURL = url
                    self.soundFontName = url?.lastPathComponent ?? "Apple GM (built in)"
                    self.updateVelocityLock()   // soundFontURL is set now (built-in or not)
                    self.statusMessage = result.message.isEmpty ? message : result.message
                    self.rememberFont(url)
                    self.sendBendRange()
                    if atLaunch, let missing = self.missingFont {
                        self.statusMessage = "Could not load " + URL(fileURLWithPath: missing).lastPathComponent + ": the file is missing. macPiano will try again the next time it opens."
                    } else {
                        self.missingFont = nil
                        self.saveSelection()
                    }
                } else {
                    self.statusMessage = result.message
                }
                self.applyExtras()   // a switch clicked while this was loading
            }
        }
    }

    // chosen: false for a program change that a MIDI keyboard sent; it doesn't replace a soundfont that is only missing.
    func selectPreset(_ i: Int, chosen: Bool = true) {
        guard i >= 0 && i < presets.count else { return }
        let p = presets[i]
        let url = soundFontURL ?? PianoEngine.appleGM
        let extras = SoundExtras.of(p, builtIn: isBuiltInBank, generalMIDI: generalMIDIBank)
        isLoading = true
        loadQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.performLoad(p, from: url, extras: extras)
            DispatchQueue.main.async {
                self.isLoading = false
                if result.ok {
                    self.extraPairs = result.pairs
                    self.seats.clear()
                    self.loadedExtras = extras
                    self.loadedStereo = result.stereo
                    self.noteState.chord.pedalUp()
                    self.presetIndex = i
                    self.statusMessage = result.message
                    self.sendBendRange()
                    if chosen { self.missingFont = nil }
                    if self.missingFont == nil { self.saveSelection() }
                } else {
                    self.statusMessage = result.message
                }
                self.applyExtras()   // a switch clicked while this was loading
            }
        }
    }

    // A flag for stereo or the high strings was clicked: the same sound is loaded again, with or without it.
    private var loadedExtras: SoundExtras?   // nil = this sound gets nothing extra
    private var loadedStereo = false          // an electric piano with its own stereo
    private lazy var vibrato = StereoVibrato(Array(samplers[0..<4]))   // the pairs that an electric piano can use
    private func applyExtras() {
        vibrato.set(loadedStereo ? nil : loadedExtras?.motion)
        guard !isLoading, let loaded = loadedExtras, loaded != loaded.updated else { return }
        loadedExtras = loaded.updated   // once, also if loading fails
        selectPreset(presetIndex, chosen: false)
    }

    // MIDI program change from a hardware keyboard
    private func selectProgramNumber(_ n: Int) {
        var match: Int? = nil
        if presetIndex < presets.count {
            let cur = presets[presetIndex]
            match = presets.firstIndex(where: { $0.program == n && $0.msb == cur.msb && $0.lsb == cur.lsb })
        }
        if match == nil {
            match = presets.firstIndex(where: { $0.program == n })
        }
        if let m = match { selectPreset(m, chosen: false) }
    }

    private func saveSelection() {
        let defaults = UserDefaults.standard
        if let url = soundFontURL {
            defaults.set(url.path, forKey: "soundFontPath")
        } else {
            defaults.removeObject(forKey: "soundFontPath")
        }
        if presetIndex < presets.count {
            let p = presets[presetIndex]
            defaults.set(p.msb, forKey: "presetMSB")
            defaults.set(p.lsb, forKey: "presetLSB")
            defaults.set(p.program, forKey: "presetProgram")
        }
    }

    func chooseSoundFont() {
        let panel = NSOpenPanel()
        panel.title = "Choose a SoundFont (.sf2) or DLS bank"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "sf2"), UTType(filenameExtension: "dls")].compactMap { $0 }
        if panel.runModal() == .OK, let url = panel.url {
            openBank(url)
        }
    }

    func useBuiltInSound() {
        openBank(nil)
    }

    var keysBlocked = false
    var isBuiltInBank: Bool { return soundFontURL == nil }

    func dismissStatus() {
        statusMessage = ""
    }

    func stepPreset(_ delta: Int) {
        if presets.isEmpty { return }
        selectPreset((presetIndex + delta + presets.count) % presets.count)
    }

    // Used by VoiceOver to play a key once
    func tap(_ note: Int) {
        noteOn(note)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.noteOff(note)
        }
    }

    static let builtInID = "builtin"

    var currentFontID: String {
        return soundFontURL?.path ?? PianoEngine.builtInID
    }

    var recentEntries: [RecentFont] {
        return recentFonts.filter { FileManager.default.fileExists(atPath: $0) }.map { RecentFont(id: $0, name: URL(fileURLWithPath: $0).lastPathComponent) }
    }

    private func rememberFont(_ url: URL?) {
        guard let url = url else { return }
        var list = recentFonts.filter { $0 != url.path }
        list.insert(url.path, at: 0)
        if list.count > settings.maxRecents { list = Array(list.prefix(settings.maxRecents)) }
        recentFonts = list
        UserDefaults.standard.set(list, forKey: "recentFonts")
    }

    func openRecent(_ id: String) {
        if id == PianoEngine.builtInID {
            useBuiltInSound()
            return
        }
        if FileManager.default.fileExists(atPath: id) {
            openBank(URL(fileURLWithPath: id))
        } else {
            statusMessage = "That file no longer exists: " + URL(fileURLWithPath: id).lastPathComponent
            recentFonts.removeAll { $0 == id }
            UserDefaults.standard.set(recentFonts, forKey: "recentFonts")
        }
    }

    func clearRecents() {
        recentFonts = []
        UserDefaults.standard.removeObject(forKey: "recentFonts")
    }

    private func trimRecents() {
        if recentFonts.count > settings.maxRecents {
            recentFonts = Array(recentFonts.prefix(settings.maxRecents))
            UserDefaults.standard.set(recentFonts, forKey: "recentFonts")
        }
    }

    // MARK: Settings hooks

    private func setupSettingsObservers() {
        settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.$keyboardRange.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.keyboardRangeChanged() } }.store(in: &cancellables)
        touchScroll.$state.sink { [weak self] st in self?.syncOctaveToScroll(st) }.store(in: &cancellables)   // Touch Mode: scroll position sets the octave
        settings.$a4.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.sendBendRange() } }.store(in: &cancellables)
        settings.$outputDeviceUID.dropFirst().sink { [weak self] uid in DispatchQueue.main.async { self?.applyOutputDevice(uid) } }.store(in: &cancellables)
        settings.$midiDisabled.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.connectMIDISources() } }.store(in: &cancellables)
        settings.$maxRecents.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.trimRecents() } }.store(in: &cancellables)
        if !settings.outputDeviceUID.isEmpty { applyOutputDevice(settings.outputDeviceUID) }
        settings.$appearance.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.applyAppearance() } }.store(in: &cancellables)
        applyAppearance()
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuTracking = true
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuTracking = false
        }
        refreshOutputDevices()
    }

    func applyAppearance() {
        switch settings.appearance {
        case 1:
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case 2:
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApplication.shared.appearance = nil
        }
    }

    func refreshOutputDevices() {
        outputDevices = PianoEngine.listOutputDevices()
    }

    private static func deviceString(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cf: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &cf) != noErr { return "" }
        if let c = cf { return c.takeRetainedValue() as String }
        return ""
    }

    private static func listOutputDevices() -> [AudioOutputDevice] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        if AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) != noErr { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        if AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) != noErr { return [] }
        var out: [AudioOutputDevice] = []
        for id in ids {
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            if AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) != noErr || streamSize == 0 { continue }
            let uid = deviceString(id, kAudioDevicePropertyDeviceUID)
            if uid.isEmpty { continue }
            let name = deviceString(id, kAudioObjectPropertyName)
            out.append(AudioOutputDevice(id: id, uid: uid, name: name.isEmpty ? uid : name))
        }
        return out
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        if AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) != noErr { return nil }
        return device
    }

    func applyOutputDevice(_ uid: String) {
        var target: AudioDeviceID? = nil
        if uid.isEmpty {
            target = PianoEngine.defaultOutputDevice()
        } else {
            target = PianoEngine.listOutputDevices().first(where: { $0.uid == uid })?.id
        }
        guard let device = target else {
            statusMessage = "That output device is not available, using the system default"
            return
        }
        engine.stop()
        do {
            try engine.outputNode.auAudioUnit.setDeviceID(device)
            statusMessage = ""
        } catch {
            statusMessage = "Could not switch output device: " + error.localizedDescription
        }
        startEngine()
    }

    // MARK: Notes

    // Harpsichord lock (see VelocityPolicy): recomputed when the preset or the experimental flag changes.
    private var flagsObserver: AnyCancellable?
    func updateVelocityLock() {
        lanes.setFading(bendFades, now: ProcessInfo.processInfo.systemUptime)   // another instrument during a held bend
        var harpsichord = false
        if presetIndex < presets.count {
            let p = presets[presetIndex]
            harpsichord = VelocityPolicy.isHarpsichord(name: p.name, program: p.program, msb: p.msb, builtIn: isBuiltInBank)
        }
        let locked = VelocityPolicy.isLocked(harpsichord: harpsichord, controlEnabled: ExperimentalFlags.shared.isOn(.harpsichordVelocity))
        if levels.velocityLocked != locked { levels.velocityLocked = locked }
    }

    func noteOn(_ note: Int, velocity v: Int? = nil) {
        guard note >= 0 && note <= 127 else { return }
        // Every source (keys, mouse, touch, MIDI) ends up here, so the harpsichord lock covers them all.
        let vel = VelocityPolicy.effective(requested: v ?? velocity, locked: levels.velocityLocked)
        if let old = sounding[note] {
            samplers[old.sampler].stopNote(UInt8(old.pitch), onChannel: 0)
            if pedal.isDown { pedalRinging[old.lane] = true }
            seats.stop(old.pitch, pedalDown: pedal.isDown, now: ProcessInfo.processInfo.systemUptime)
        }
        let s = note + settings.transpose
        if s >= 0 && s <= 127 {
            let now = ProcessInfo.processInfo.systemUptime
            let lane = lanes.laneForNote(ringing: ringingLanes, now: now)
            sendBends()   // a lane that was still bent is in tune before the note starts
            let pair: Int
            switch extraPairs {
            case .none: pair = 0
            case .highStrings: pair = s >= HighStrings.first ? 1 : 0
            case .brassSeats: pair = seats.start(s, now: now)
            }
            let sampler = lane + 2 * pair
            samplers[sampler].startNote(UInt8(s), withVelocity: UInt8(vel), onChannel: 0)
            sounding[note] = (s, lane, sampler)
            noteState.chord.noteOn(note, pitch: s, pedalDown: pedal.isDown, locked: pedal.locked, now: ProcessInfo.processInfo.systemUptime)
        }
        activeNotes.insert(note)
    }

    func noteOff(_ note: Int) {
        guard note >= 0 && note <= 127 else { return }
        if let s = sounding.removeValue(forKey: note) {
            samplers[s.sampler].stopNote(UInt8(s.pitch), onChannel: 0)
            if pedal.isDown { pedalRinging[s.lane] = true }
            seats.stop(s.pitch, pedalDown: pedal.isDown, now: ProcessInfo.processInfo.systemUptime)
        }
        noteState.chord.noteOff(note, pedalDown: pedal.isDown, now: ProcessInfo.processInfo.systemUptime)
        activeNotes.remove(note)
    }

    // Mouse: one note follows the pointer, so you can drag across keys
    // depth is how far down the key the pointer is (0 = back edge, 1 = front edge)
    func mouseTo(_ note: Int?, depth: Double = 1.0) {
        if note == mouseNote { return }
        if let old = mouseNote { noteOff(old) }
        mouseNote = note
        if let n = note {
            noteOn(n, velocity: positionVelocity(depth: depth))
        }
    }

    // Velocity from where the key was hit (shared by mouse and touch); nil = use the velocity slider.
    private func positionVelocity(depth: Double) -> Int? {
        guard settings.mouseVelocityByPosition else { return nil }
        let softest = 20.0
        let loudest = Double(max(velocity, 21))
        return Int(softest + (loudest - softest) * min(1.0, max(0.0, depth)))
    }

    // Direct touch (macOS 27): every finger plays its own note and slides across keys; the mouse above stays
    // single-note. Same position-based velocity rule as the mouse.
    private var touchNotes = TouchNotes()
    func touchTo(_ id: Int, note: Int?, depth: Double = 1.0) {
        let change = touchNotes.move(id, to: note)
        if let off = change.off { noteOff(off) }
        if let on = change.on { noteOn(on, velocity: positionVelocity(depth: depth)) }
    }
    func touchEnded(_ id: Int) { touchTo(id, note: nil) }

    func panic(keepLock: Bool = false) {
        for s in sounding.values {
            samplers[s.sampler].stopNote(UInt8(s.pitch), onChannel: 0)
        }
        sounding.removeAll()
        seats.clear()
        pedalRinging = [false, false]
        activeNotes.removeAll()
        noteState.chord.clear()
        heldKeys.removeAll()
        mouseNote = nil
        _ = touchNotes.clear()
        pedal = PedalState(locked: keepLock && pedal.locked)   // releases every source; Reset Input also unlocks
        steerBend(0)
        samplers.forEach { $0.sendController(123, withValue: 0, onChannel: 0) }
    }

    func shiftOctave(_ delta: Int) {
        guard KeyInputPolicy.octaveShiftActive(touchMode: touchModeOn) else { return }   // Touch Mode: the scroll position sets the octave
        octaveShift = clampedOctave(octaveShift + delta)
    }

    // The octave shift limited by the Settings limit and by the keyboard range (the top range ends at the top key).
    func clampedOctave(_ shift: Int) -> Int {
        let limit = settings.octaveRange
        return max(keyboardRange.minOctaveShift(limit: limit), min(min(limit, keyboardRange.maxOctaveShift), shift))
    }

    // Touch Mode: the computer-keyboard octave follows the scroll position (see ScrollOctave). Called on every change
    // of the visible window (live while scrolling, on snapping, on resize, mode and scale changes).
    func syncOctaveToScroll(_ st: KeyScroll) {
        guard touchModeOn, st.total > 0, !syncOctaveSuspended else { return }
        guard let shift = ScrollOctave.octaveShift(firstIndex: st.firstIndex, strip: touchStrip, limit: settings.octaveRange, maxShift: keyboardRange.maxOctaveShift, minShift: keyboardRange.minOctaveShift(limit: settings.octaveRange)) else { return }
        if shift != octaveShift { octaveShift = shift }
    }

    // The range setting changed: keep the octave inside it and release notes that no longer have a key.
    func keyboardRangeChanged() {
        let range = keyboardRange
        for (code, note) in heldKeys where !range.contains(note) { handleKeyUp(code) }
        for note in activeNotes where !range.contains(note) { noteOff(note) }
        let shift = clampedOctave(octaveShift)
        if shift != octaveShift { octaveShift = shift }
    }

    func changeVelocity(_ delta: Int) {
        if levels.velocityLocked { return }
        velocity = max(1, min(127, velocity + delta))
    }

    // MARK: Sustain and pitch bend

    func setPedalLocked(_ on: Bool) { pedal.setLocked(on) }
    func setPedalMouse(_ on: Bool) { pedal.setMouse(on) }

    func setBendRange(_ semitones: Int) {
        bendRange = semitones
        sendBendRange()
        UserDefaults.standard.set(semitones, forKey: "bendRange")
    }

    // Some styles go a few cents past the bend range, so the samplers always get one semitone more and the bends are scaled.
    // Always, because changing the range under a ringing note would make it jump.
    private var sentRange: Int { return bendRange + 1 }

    // The style for the loaded sound; nil = linear.
    var guitarStyle: GuitarStyle? {
        return settings.bendStyle.guitar(automatic: bendSound?.pick.style)
    }

    // What the loaded instrument is, whatever the style.
    private var bendSound: AutomaticBend.Sound? {
        guard presetIndex < presets.count else { return nil }
        return AutomaticBend.sound(presets[presetIndex], builtIn: isBuiltInBank, generalMIDI: generalMIDIBank)
    }
    var bendFades: Bool { bendSound?.fades ?? false }

    private func guitarBend() -> GuitarBend? {
        guard let style = guitarStyle else { return nil }
        return GuitarBend(style: style, section: BendSpeed.section(settings.bendSpeed), range: bendRange, touch: .random(), fades: bendFades)
    }

    // Standard MIDI RPN 0 (pitch bend sensitivity)
    private func sendBendRange() {
        samplers.forEach { $0.sendController(101, withValue: 0, onChannel: 0) }
        samplers.forEach { $0.sendController(100, withValue: 0, onChannel: 0) }
        samplers.forEach { $0.sendController(6, withValue: UInt8(sentRange), onChannel: 0) }
        samplers.forEach { $0.sendController(38, withValue: 0, onChannel: 0) }
        samplers.forEach { $0.sendController(101, withValue: 127, onChannel: 0) }
        samplers.forEach { $0.sendController(100, withValue: 127, onChannel: 0) }
        samplers.forEach { $0.globalTuning = Float(1200.0 * log2(settings.a4 / 440.0)) }
        lastRawBend = [-1, -1]   // also runs after an instrument change: the new sound gets the bend of this moment
        sendBends()
    }

    // Lanes with notes that are held or kept by the pedal.
    private var ringingLanes: [Bool] {
        return [0, 1].map { lane in pedalRinging[lane] || sounding.values.contains { $0.lane == lane } }
    }

    // Sends each lane's bend to its sampler, only when it changed.
    private func sendBends() {
        for (i, sampler) in samplers.enumerated() where sampler.volume != Float(lanes.gains[i % 2]) { sampler.volume = Float(lanes.gains[i % 2]) }
        for (i, value) in lanes.values.enumerated() {
            let v = value * Double(bendRange) / Double(sentRange)
            let raw = 8192 + Int((v * (v >= 0 ? 8191 : 8192)).rounded())
            if raw == lastRawBend[i] { continue }
            lastRawBend[i] = raw
            for pair in 0..<BrassSeats.count { samplers[i + 2 * pair].sendPitchBend(UInt16(raw), onChannel: 0) }
        }
    }

    // MIDI wheel, slider while it is dragged in a linear bend, Reset Input: every note and the slider follow exactly.
    private func steerBend(_ v: Double) {
        lanes.steer(max(-1, min(1, v)), ringing: ringingLanes)
        sendBends()
        bendTimer?.invalidate()
        bendTimer = nil
        stopBendDisplay()
        bendMotion.jump(to: lanes.value)
        showBend()
    }

    // The slider under the mouse or a finger.
    func setBend(_ v: Double) {
        guard let guitar = guitarBend() else { steerBend(v); return }
        let v = max(-1, min(1, v))
        lanes.drag(to: v, ringing: ringingLanes, now: ProcessInfo.processInfo.systemUptime, guitar: guitar)
        sendBends()
        stopBendDisplay()
        bendMotion.jump(to: v)                    // the thumb stays under the mouse, without the vibrato
        showBend()
        startBendTimer()
    }

    // Only the keys that are held now count, not their order: 1 = down, 2 = up, both = the middle, none = let go.
    private func bendKeysChanged() {
        let down = downKeys.contains(KeyMap.bendDown), up = downKeys.contains(KeyMap.bendUp)
        setBendTarget((up ? 1 : 0) - (down ? 1 : 0), held: down || up)
    }

    // Keys 1 / 2, and the slider when the mouse lets go: the pitch glides (see BendCurve). Not held = let go.
    func setBendTarget(_ t: Double, held: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !held {
            lanes.release(speed: 60 * max(0.35, settings.bendSpeed * 3.0), now: now, guitar: guitarBend())
        } else {
            lanes.bend(to: t, speed: 60 * settings.bendSpeed, ringing: ringingLanes, now: now, guitar: guitarBend())
        }
        sendBends()
        startBendDisplay(now)
        startBendTimer()
    }

    private func startBendTimer() {
        if bendTimer != nil { return }
        let timer = Timer(timeInterval: 1.0 / (guitarStyle == nil ? 120.0 : 240.0), repeats: true) { [weak self] _ in self?.stepBend() }
        RunLoop.main.add(timer, forMode: .common)
        bendTimer = timer
    }

    // The sound: steady steps, 120 a second (240 for a vibrato).
    private func stepBend() {
        lanes.step(ProcessInfo.processInfo.systemUptime)
        sendBends()
        if !lanes.isMoving {
            bendTimer?.invalidate()
            bendTimer = nil
        }
    }

    // The slider: one step for each frame of the display, for the time that frame is shown. With the sound's timer it moved
    // unevenly (22 pixels, 7, 22, 7...), which looked like a low frame rate in slow bends.
    private func startBendDisplay(_ now: TimeInterval) {
        if bendDisplay != nil { return }
        bendStepped = now
        let target = DisplayTarget { [weak self] in self?.stepBendDisplay($0) }
        guard let link = (NSApp?.mainWindow?.screen ?? NSScreen.main)?.displayLink(target: target, selector: #selector(DisplayTarget.step)) else {
            bendMotion.jump(to: lanes.value(at: .greatestFiniteMagnitude))   // no display: nothing to animate
            showBend()
            return
        }
        link.add(to: .main, forMode: .common)
        bendDisplay = link
    }

    private func stepBendDisplay(_ shown: TimeInterval) {
        let time = max(shown, bendStepped)
        let target = lanes.value(at: time)
        var settled = true
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            bendMotion.jump(to: target)
        } else {
            settled = bendMotion.step(toward: target, seconds: time - bendStepped)
        }
        bendStepped = time
        showBend()
        if settled && !lanes.isGliding { stopBendDisplay() }
    }

    private func stopBendDisplay() {
        bendDisplay?.invalidate()
        bendDisplay = nil
    }

    private func showBend() {
        if bend.value != bendMotion.slider { bend.value = bendMotion.slider }
        if bend.squish != bendMotion.squish { bend.squish = bendMotion.squish }
    }

    // MARK: Computer keyboard

    // Key events normally arrive through the NSEvent monitor, and only while macPiano owns the keyboard.
    // While a mouse button is held down on a control, macOS can stop delivering key events to the app, which
    // left notes unplayable or stuck. So a timer also polls the real key state. The poll reads the physical
    // keyboard whoever has focus (Spotlight, Raycast, input methods ... keep macPiano active and key), so it
    // may only START keys while a mouse button pressed inside macPiano is held (KeyInputPolicy); it always
    // takes RELEASES. Both paths feed handleKeyDown / handleKeyUp, and downKeys makes sure each press or
    // release is applied only once. Losing key-window status releases every computer-key note
    // (releaseComputerKeys); MIDI notes and the pedal lock are untouched.

    private func log(_ text: String) {
        if !debugLog { return }
        let line = String(format: "%.3f ", Date().timeIntervalSince1970) + text + String(Character(UnicodeScalar(UInt8(10))))
        let path = "/tmp/macpiano.log"
        if let data = line.data(using: .utf8) {
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            } else {
                FileManager.default.createFile(atPath: path, contents: data)
            }
        }
    }

    // The extra note keys of ISO or JIS keyboards.
    var keyboards = KeyboardTypes.shared
    var extraKeys: ExtraKeys { return keyboards.extraKeys }

    private func isActiveKey(_ code: UInt16) -> Bool {
        return KeyInputPolicy.isActiveKey(code, sustainKey: settings.sustainKey, extra: extraKeys)
    }

    private func keysSuspended() -> Bool {
        if keysBlocked || menuTracking || !NSApp.isActive || NSApp.modalWindow != nil { return true }
        guard let window = NSApp.keyWindow else { return true }
        return window.title != "macPiano"
    }

    // Plain, unmapped key presses in the piano window are dropped here so they never travel the responder
    // chain to the system error beep. Command/Control/Option shortcuts, text editing, Space/Tab (focus and
    // button activation) and the arrow keys (focused sliders) are left alone. Only reached when the piano
    // window is key and no popover or menu is open (see keysSuspended).
    private func swallowsUnmapped(_ event: NSEvent) -> Bool {
        if event.type != .keyDown { return false }
        if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return false }
        if NSApp.keyWindow?.firstResponder is NSText { return false }
        switch event.keyCode {
        case 48, 49, 123, 124, 125, 126: return false
        default: return true
        }
    }

    private func startKeyboardCapture() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self = self else { return event }
            if self.keysSuspended() { return event }
            let code = event.keyCode
            if event.type == .keyDown, !event.isARepeat, let e = event.cgEvent {
                self.keyboards.keyPressed(sender: KeyInputPolicy.sender(of: e), number: Int(e.getIntegerValueField(.keyboardEventKeyboardType)))
            }
            if !self.isActiveKey(code) {
                // An extra key held on one keyboard while another one was played: its release still counts.
                if event.type == .keyUp, self.downKeys.contains(code) { self.handleKeyUp(code); return nil }
                return self.swallowsUnmapped(event) ? nil : event
            }
            if event.type == .keyDown {
                if !event.modifierFlags.intersection([.command, .control]).isEmpty { return event }
                if event.isARepeat {
                    if code == KeyMap.velocityDown { self.changeVelocity(-self.settings.velocityStep) }
                    if code == KeyMap.velocityUp { self.changeVelocity(self.settings.velocityStep) }
                    return nil
                }
                self.log("monitor keyDown " + String(code))
                self.handleKeyDown(code)
            } else {
                self.log("monitor keyUp " + String(code))
                self.handleKeyUp(code)
            }
            return nil
        }
    }

    // Tracks mouse buttons pressed inside the app (local monitors only see events delivered to its windows)
    // and releases the computer-key notes when the piano window stops being key.
    private func startFocusWatch() {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp]) { [weak self] event in
            switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                guard let self = self else { return event }
                self.pressTracker.reset()
                self.mouseDownInApp = PolledPresses.mousePressCounts(ownedTicks: self.ownedTicks)   // not the click that activates macPiano
            default: if NSEvent.pressedMouseButtons == 0 { self?.mouseDownInApp = false }
            }
            return event
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let window = note.object as? NSWindow, window.title == "macPiano" else { return }
            self?.releaseComputerKeys()
        }
    }

    // Releases every note and key function started from the computer keyboard (notes, sustain key, bend keys).
    func releaseComputerKeys() {
        if !downKeys.isEmpty { log("release computer keys (window resigned key)") }
        for code in Array(downKeys) { handleKeyUp(code) }
        downKeys.removeAll()
        polledDown.removeAll()
        pressTracker.reset()
    }

    private func startKeyPolling() {
        let timer = Timer(timeInterval: 1.0 / 100.0, repeats: true) { [weak self] _ in self?.pollKeys() }
        RunLoop.main.add(timer, forMode: .common)
        keyPollTimer = timer
    }

    // A release is only taken from polling for keys that polling has already seen as down, so if the
    // system ever refuses to report key state, polling does nothing and the event monitor still works.
    // A start needs a real press (PolledPresses), never just a 'down' reading.
    private func pollKeys() {
        if NSEvent.pressedMouseButtons == 0 { mouseDownInApp = false }
        let suspended = keysSuspended()
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let modifiersDown = flags.contains(.maskCommand) || flags.contains(.maskControl)
        ownedTicks = suspended ? 0 : min(ownedTicks + 1, PolledPresses.ownedTicks)
        let mayStart = !suspended && mouseDownInApp
        if !mayStart { pressTracker.reset() }
        for code in KeyMap.tracked + extraKeys.codes {
            if !isActiveKey(code) { continue }
            let down = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code))
            let pressed = mayStart && pressTracker.read(code, down: down)
            if down {
                if !downKeys.contains(code) {
                    if !KeyInputPolicy.pollMayStart(suspended: suspended, mouseHeldInApp: mouseDownInApp, modifiersDown: modifiersDown, realPress: pressed) { continue }
                    log("poll keyDown " + String(code))
                    handleKeyDown(code)
                }
                polledDown.insert(code)
            }
            if !down, downKeys.contains(code) && polledDown.contains(code) {
                log("poll keyUp " + String(code))
                handleKeyUp(code)
            }
        }
    }

    func handleKeyDown(_ code: UInt16) {
        if downKeys.contains(code) { return }
        downKeys.insert(code)
        let extra = extraKeys
        if KeyMap.isNoteKey(code, extra: extra) {
            // With a scale on, black-key letters are silent. The note is stored per key, so a later release
            // is correct even if the scale or octave changed while the key was held.
            guard let offset = KeyMap.offset(for: code, scale: scale, extra: extra) else { return }
            let note = baseNote + offset
            // No key on screen for this note (above the top key): silent, no beep, nothing to release.
            if !keyboardRange.contains(note) { return }
            heldKeys[code] = note
            noteOn(note)
            return
        }
        switch code {
        case KeyMap.octaveDown:
            shiftOctave(-1)
        case KeyMap.octaveUp:
            shiftOctave(1)
        case KeyMap.velocityDown:
            changeVelocity(-settings.velocityStep)
        case KeyMap.velocityUp:
            changeVelocity(settings.velocityStep)
        case KeyMap.bendDown, KeyMap.bendUp:
            bendKeysChanged()
        case KeyMap.sustain, KeyMap.sustainAlt:
            pedal.setSpace(true)
        default:
            break
        }
    }

    func handleKeyUp(_ code: UInt16) {
        if !downKeys.contains(code) { return }
        downKeys.remove(code)
        polledDown.remove(code)
        if let note = heldKeys.removeValue(forKey: code) {
            noteOff(note)
            return
        }
        switch code {
        case KeyMap.sustain, KeyMap.sustainAlt:
            pedal.setSpace(false)
        case KeyMap.bendDown, KeyMap.bendUp:
            bendKeysChanged()
        default:
            break
        }
    }

    // MARK: MIDI input

    private func setupMIDI() {
        MIDIClientCreateWithBlock("macPiano" as CFString, &midiClient) { [weak self] notification in
            let id = notification.pointee.messageID
            if id == .msgSetupChanged || id == .msgObjectAdded || id == .msgObjectRemoved {
                DispatchQueue.main.async { self?.connectMIDISources() }
            }
        }
        MIDIInputPortCreateWithProtocol(midiClient, "Input" as CFString, ._1_0, &midiPort) { [weak self] eventList, _ in
            self?.handleEventList(eventList)
        }
        connectMIDISources()
    }

    private func connectMIDISources() {
        var all: [MIDIInputInfo] = []
        var active: [String] = []
        let disabled = settings.midiDisabled
        let count = MIDIGetNumberOfSources()
        for i in 0..<count {
            let source = MIDIGetSource(i)
            var uid: Int32 = 0
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &uid)
            var cfName: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(source, kMIDIPropertyDisplayName, &cfName)
            var name = "MIDI source"
            if let n = cfName?.takeRetainedValue() { name = n as String }
            all.append(MIDIInputInfo(id: Int(uid), name: name))
            if disabled.contains(Int(uid)) {
                MIDIPortDisconnectSource(midiPort, source)
            } else {
                MIDIPortConnectSource(midiPort, source, nil)
                active.append(name)
            }
        }
        midiDevices = all
        midiSources = active
    }

    private func handleEventList(_ list: UnsafePointer<MIDIEventList>) {
        var messages: [[UInt8]] = []
        for packetPtr in list.unsafeSequence() {
            let packet = packetPtr.pointee
            let wordCount = Int(packet.wordCount)
            let words: [UInt32] = withUnsafeBytes(of: packet.words) { raw in
                Array(raw.bindMemory(to: UInt32.self).prefix(wordCount))
            }
            var i = 0
            while i < words.count {
                let w = words[i]
                let type = Int(w >> 28)
                if type == 2 {
                    messages.append([UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)])
                }
                i += PianoEngine.umpWords[type]
            }
        }
        if messages.isEmpty { return }
        DispatchQueue.main.async { [weak self] in
            for m in messages { self?.handleMIDI(m[0], m[1], m[2]) }
        }
    }

    func handleMIDI(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        if status < 0xF0 && settings.midiChannel != 0 && Int(status & 0x0F) != settings.midiChannel - 1 { return }
        if (status & 0xF0) == 0xC0 && settings.ignoreProgramChange { return }
        switch status & 0xF0 {
        case 0x90:
            if d2 > 0 { noteOn(Int(d1), velocity: Int(d2)) } else { noteOff(Int(d1)) }
        case 0x80:
            noteOff(Int(d1))
        case 0xE0:
            let raw = Int(d1) | (Int(d2) << 7)
            steerBend(raw >= 8192 ? Double(raw - 8192) / 8191.0 : Double(raw - 8192) / 8192.0)
        case 0xB0:
            if d1 == 64 {
                pedal.midi = d2 >= 64
            } else if d1 == 123 || d1 == 120 {
                panic()
            } else {
                samplers.forEach { $0.sendController(d1, withValue: d2, onChannel: 0) }
            }
        case 0xC0:
            selectProgramNumber(Int(d1))
        default:
            break
        }
    }
}

// CADisplayLink keeps its target alive, so it gets this and not the engine.
private final class DisplayTarget: NSObject {
    private let action: (TimeInterval) -> Void
    init(_ action: @escaping (TimeInterval) -> Void) { self.action = action }
    @objc func step(_ link: CADisplayLink) { action(link.targetTimestamp) }
}
