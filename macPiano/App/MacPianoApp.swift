import SwiftUI
import AppKit

@main
struct MacPianoApp: App {
    @StateObject private var piano = PianoEngine()
    @StateObject private var updates = UpdateChecker.shared
    @Environment(\.openWindow) private var openWindow

    init() {
        // Unit tests run inside macPiano and it can't answer clicks meanwhile (macOS shows the beach ball). So that copy
        // has no window, no Dock icon and never comes to the front.
        if PianoEngine.isSilent { NSApplication.shared.setActivationPolicy(.prohibited) }
        // One window only: no tabs, so View > Show Tab Bar cannot create more windows.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Tooltips appear after 0.25 s instead of the system's longer wait. AppKit reads this value (milliseconds). It is only
        // registered, so it lives in this app's memory: nothing is saved and other apps keep their own delay.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
        // Carry settings over from the old bundle ID (com.yosemite.macpiano), once.
        let d = UserDefaults.standard
        if d.object(forKey: "migratedFromOldBundleID") == nil {
            if let old = d.persistentDomain(forName: "com.yosemite.macpiano") {
                for (k, v) in old where d.object(forKey: k) == nil { d.set(v, forKey: k) }
            }
            d.set(true, forKey: "migratedFromOldBundleID")
        }
    }

    var body: some Scene {
        Window("macPiano", id: "main") {
            ContentView(piano: piano)
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                    #if UPDATE_TEST
                    UpdateTest.launched()
                    #endif
                    updates.startAutomaticChecks()
                }
        }
        .defaultLaunchBehavior(PianoEngine.isSilent ? .suppressed : .automatic)
        .defaultSize(width: WindowSize.defaultWidth(onScreen: NSScreen.main?.visibleFrame.width), height: WindowSize.height)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) {
                Button("About macPiano") {
                    openWindow(id: "about")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button("Check for Updates…") { updates.check() }
                    .disabled(updates.isChecking)
                Toggle("Include Beta Releases", isOn: $updates.includeBeta)
            }
            CommandGroup(replacing: .help) {
                Button("Reset Input") { piano.panic() }
                    .keyboardShortcut(".", modifiers: .command)
            }
        }
        Window("About macPiano", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        Window("Identify Your Keyboard", id: KeyboardSetup.windowID) {
            KeyboardSetupView(setup: .shared)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .commandsRemoved()
        Settings {
            SettingsView(piano: piano, settings: piano.settings)
        }
    }
}
