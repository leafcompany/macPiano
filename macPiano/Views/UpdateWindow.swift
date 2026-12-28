import SwiftUI
import AppKit
import Sparkle

// Check for Updates... (manual only, no background checks). Sparkle reads the update feed, downloads, checks the signature,
// installs and reopens macPiano; this file is its window. Nothing is downloaded before the click on Update.
@MainActor
final class UpdateChecker: NSObject, ObservableObject {
    static let shared = UpdateChecker()
    @Published private(set) var isChecking = false
    @Published var includeBeta = BetaPreference.isOn() { didSet { BetaPreference.set(includeBeta) } }

    private let state = UpdateState()
    private var updater: SPUUpdater?
    private var window: NSWindow?
    private var choose: ((SPUUserUpdateChoice) -> Void)?   // Sparkle waits for Update or Later
    private var cancelDownload: (() -> Void)?
    private var installWhenFound = false                   // Update was clicked again after a failure

    func check() {
        if let window, window.isVisible, !state.hasFailed { return show(window) }
        guard !isChecking else { return }
        begin()
    }

    private func begin() {
        isChecking = true
        do {
            if updater == nil {
                let u = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
                try u.start()
                updater = u
            }
            updater?.checkForUpdates()
        } catch {
            fail(error)
        }
    }

    // MARK: The buttons

    fileprivate func update() {
        if let choose {
            self.choose = nil
            state.phase = .downloading(nil)
            choose(.install)
        } else {                       // after a failure: a new round that goes straight to the download
            installWhenFound = true
            state.phase = .downloading(nil)
            begin()
        }
    }

    // Later, Cancel and the close button: the app that is running stays as it is.
    fileprivate func close() {
        guard state.phase != .installing else { return }
        installWhenFound = false
        let choose = self.choose, cancel = cancelDownload
        self.choose = nil
        cancelDownload = nil
        window?.delegate = nil
        window?.close()
        window = nil
        choose?(.dismiss)
        cancel?()
    }

    // MARK: Windows and messages

    private func show(_ w: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func showWindow() {
        if let window { return show(window) }
        let w = NSWindow(contentViewController: NSHostingController(rootView: UpdateView(state: state, update: { [weak self] in self?.update() },
                                                                                       close: { [weak self] in self?.close() })))
        w.title = "Software Update"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        show(w)
    }

    private func alert(_ title: String, _ text: String, style: NSAlert.Style = .informational) {
        #if UPDATE_TEST
        UpdateTest.log("alert: " + title + " | " + text)
        #else
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.alertStyle = style
        a.addButton(withTitle: "OK")
        a.runModal()
        #endif
    }

    // While the update window is open the message goes there, else (the check itself failed) into an alert.
    private func fail(_ error: Error) {
        isChecking = false
        installWhenFound = false
        choose = nil
        cancelDownload = nil
        let e = error as NSError
        if e.code == 4007 && e.domain == SUSparkleErrorDomain {      // the password question of macOS was cancelled
            state.phase = .failed("")
            return
        }
        var failure = UpdateRules.failure(e)
        if window == nil && failure == .download { failure = .offline }   // the feed itself, there is no update yet
        let text = UpdateRules.message(failure)
        #if UPDATE_TEST
        var inner = e.userInfo[NSUnderlyingErrorKey] as? NSError
        while let i = inner { UpdateTest.log("  inside: \(i.domain) \(i.code) " + i.localizedDescription); inner = i.userInfo[NSUnderlyingErrorKey] as? NSError }
        UpdateTest.log("error \(e.code): " + text)
        #endif
        if window != nil { state.phase = .failed(text) } else { alert("Couldn't check for updates", text, style: .warning) }
    }
}

extension UpdateChecker: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()
        return false
    }
}

extension UpdateChecker: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> { UpdateRules.channels(includeBeta: includeBeta) }
    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }
    func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }
}

// What Sparkle wants to show, in our window.
extension UpdateChecker: SPUUserDriver {
    // Never asked (see updaterShouldPromptForPermissionToCheck); the answer would be no.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    func showUpdateFound(with item: SUAppcastItem, state found: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        isChecking = false
        if installWhenFound && window != nil {
            installWhenFound = false
            reply(.install)
            return
        }
        state.version = UpdateRules.display(item.displayVersionString)
        state.title = item.title ?? "macPiano " + state.version
        state.notes = ReleaseNotes.blocks(from: item.itemDescription ?? "")
        state.phase = .found
        choose = reply
        showWindow()
        #if UPDATE_TEST
        UpdateTest.found(state) { [weak self] in self?.update() }
        #endif
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        isChecking = false
        installWhenFound = false
        if window != nil { state.phase = .failed(""); close() }   // the update was taken back in the meantime
        let reason = ((error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)?.intValue
        if reason == Int(SPUNoUpdateFoundReason.systemIsTooOld.rawValue) {
            alert("Your macOS is too old for the new version", "The new version of macPiano needs a newer macOS.")
        } else {
            alert("macPiano is up to date", "You have the latest version: macPiano " + AppVersion.currentDisplay + ".")
        }
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        state.received = 0
        state.expected = 0
        state.phase = .downloading(nil)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { state.expected = expectedContentLength }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        state.received += length
        if state.expected > 0 { state.phase = .downloading(min(1, Double(state.received) / Double(state.expected))) }
    }

    func showDownloadDidStartExtractingUpdate() {
        cancelDownload = nil
        state.phase = .installing
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    // The click on Update already said yes.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { reply(.install) }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        state.phase = .installing
        #if UPDATE_TEST
        UpdateTest.log("installing, app has quit: \(applicationTerminated)")
        #endif
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }

    func showUpdateInFocus() { if let window { show(window) } }

    // The end of a round, also after a failure: then the window stays open with the message.
    func dismissUpdateInstallation() {
        isChecking = false
        choose = nil
        cancelDownload = nil
        if state.hasFailed { return }
        window?.delegate = nil
        window?.close()
        window = nil
    }
}

@MainActor
final class UpdateState: ObservableObject {
    enum Phase: Equatable {
        case found
        case downloading(Double?)   // 0...1, nil = not known yet
        case installing
        case failed(String)
    }
    @Published var phase: Phase = .found {
        didSet {
            #if UPDATE_TEST
            if case .downloading(let f?) = phase, f < 1 { return }
            UpdateTest.log("phase \(phase)")
            #endif
        }
    }
    var hasFailed: Bool { if case .failed = phase { return true } else { return false } }
    var version = ""
    var title = ""
    var notes: [ReleaseNotes.Block] = []
    var received: UInt64 = 0
    var expected: UInt64 = 0
}

struct UpdateView: View {
    @ObservedObject var state: UpdateState
    let update: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("A new version of macPiano is available")
                    .font(.headline)
                Text("macPiano " + state.version + " is available. You have " + AppVersion.currentDisplay + ".")
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Text(state.title).font(.system(size: 13, weight: .semibold))
            ScrollView {
                Group {
                    if state.notes.isEmpty {
                        Text("No release notes.").foregroundColor(.secondary)
                    } else {
                        ReleaseNotesView(blocks: state.notes)
                    }
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(10)
            }
            .frame(height: 180)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            HStack(spacing: 12) {
                switch state.phase {
                case .found:
                    Spacer()
                    buttons
                case .failed(let message):
                    Text(message).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    buttons
                case .downloading(let fraction):
                    ProgressView(value: fraction).progressViewStyle(.linear).accessibilityLabel("Downloading")
                    Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                case .installing:
                    ProgressView().progressViewStyle(.linear).accessibilityLabel("Installing")
                }
            }
            .frame(minHeight: 24)
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder private var buttons: some View {
        Button("Later", action: close).keyboardShortcut(.cancelAction)
        Button("Update", action: update).keyboardShortcut(.defaultAction)
    }
}

#if UPDATE_TEST
// Only in the throwaway copies of Scripts/test-update.sh, never in a normal build: checks at launch, presses Update by
// itself and writes what happens to the file named in the Info.plist (UpdateTestLog).
@MainActor
enum UpdateTest {
    static let path = Bundle.main.object(forInfoDictionaryKey: "UpdateTestLog") as? String

    static func log(_ s: String) {
        guard let path, let line = (s + "\n").data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let f = FileHandle(forWritingAtPath: path) else { return }
        f.seekToEndOfFile()
        f.write(line)
        try? f.close()
    }

    static func launched() {
        log("launched " + AppVersion.currentDisplay + " at " + Bundle.main.bundlePath + ", setting " + (UserDefaults.standard.string(forKey: "updateTestSetting") ?? "missing"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { UpdateChecker.shared.check() }
    }

    static func found(_ state: UpdateState, update: @escaping () -> Void) {
        log("found " + state.version + ", " + state.title + ", \(state.notes.count) blocks")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            log("update pressed")
            update()
        }
    }
}
#endif
