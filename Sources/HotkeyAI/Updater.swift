import AppKit
#if canImport(Sparkle)
import Sparkle
#endif

/// Updates of the app downloaded from the website, by Sparkle, as in Ambitype. Once a day it reads the list of
/// versions on the website (`SUFeedURL` in Info.plist), which must carry the update key's signature
/// (`SURequireSignedFeed`). A newer version is downloaded from GitHub in the background, checked against the update
/// key (`SUPublicEDKey`) before it is unpacked (`SUVerifyUpdateBeforeExtraction`), then for an intact code signature,
/// and installed once nobody has used the Mac for a while, or at quit. Nothing about the user or their text is sent:
/// only the request for that file and the download.
///
/// HotkeyAI is sandboxed, so Sparkle's installer runs as its own XPC service (`SUEnableInstallerLauncherService`,
/// and the two mach-lookup exceptions in Resources/HotkeyAI-Updates.entitlements).
///
/// Only the download's build has a feed (scripts/build-installer.sh adds it). Builds for this Mac and the tests never
/// update themselves, so a build of a branch is never replaced by the published version. The Mac App Store build
/// (HotkeyAI.xcodeproj) is compiled without Sparkle at all: the App Store updates it, and Apple doesn't allow an app
/// from the store to update itself (guideline 2.4.5).
final class Updater: NSObject {
    static let shared = Updater()

    /// Nobody typed or moved the mouse for this long, and no action is running: restarting HotkeyAI for an update
    /// can't cut into anything the user is doing.
    static let idleBeforeInstall: TimeInterval = 5 * 60

#if canImport(Sparkle)
    // The menus' and Settings' words for updates exist only in this build: the App Store build has none of them.
    static let menuTitle = "Check for Updates…"
    static let settingsNote = "HotkeyAI checks for a new version once a day and installs it while you're away from the Mac."

    private var controller: SPUStandardUpdaterController?
    private var installNow: (() -> Void)?
    private var idleTimer: Timer?

    /// The build updates itself (and the menus offer "Check for Updates…").
    var available: Bool { controller != nil }

    func start() {
        guard controller == nil, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    /// Sparkle's own windows answer, so HotkeyAI comes forward first (it has no Dock icon).
    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }

    private func installIfIdle() {
        let input: [CGEventType] = [.keyDown, .flagsChanged, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]
        let idle = input.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
        let working = MainActor.assumeIsolated { AppState.shared.isWorking }
        guard idle >= Self.idleBeforeInstall, !working, let install = installNow else { return }
        idleTimer?.invalidate()
        idleTimer = nil
        installNow = nil
        install()
    }
#else
    var available: Bool { false }
    func start() {}
#endif
}

#if canImport(Sparkle)
extension Updater: SPUUpdaterDelegate {
    /// A downloaded update would wait for HotkeyAI to quit, which it rarely does: install it as soon as the user is
    /// away instead. Sparkle installs it and starts the new HotkeyAI.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installNow = immediateInstallHandler
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.installIfIdle() }
        return true
    }
}
#endif
