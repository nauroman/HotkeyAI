import AppKit
import Carbon.HIToolbox

/// Full copy of the general pasteboard (all items, all types), so we can put
/// back exactly what the user had, not just plain text.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    static func take(_ pb: NSPasteboard = .general) -> PasteboardSnapshot {
        let items = (pb.pasteboardItems ?? []).map { item -> [NSPasteboard.PasteboardType: Data] in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
        return PasteboardSnapshot(items: items)
    }

    func restore(_ pb: NSPasteboard = .general) {
        pb.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { dict -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        // Clipboard managers already recorded it when the user copied it; don't add it again.
        restored.first?.setData(Data(), forType: .transient)
        pb.writeObjects(restored)
    }
}

extension NSPasteboard.PasteboardType {
    /// nspasteboard.org marker: clipboard managers (Maccy, Paste, Raycast…) skip such content.
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
}

/// Talks to the frontmost app through synthetic ⌘A / ⌘C / ⌘V.
/// Posting keyboard events needs the "post event" privilege, which the system shows
/// under Privacy & Security → Accessibility. It is compatible with the App Sandbox.
@MainActor
enum TextBridge {
    /// What `copyText` copied.
    struct Capture {
        let text: String
        /// The text came from ⌘A ⌘C after a ⌘C that went unanswered. If that ⌘C is answered
        /// late, the whole field is selected but the text may be the old selection; see `lateWholeFieldCopy`.
        let afterSelectAll: Bool
    }

    /// Terminal apps: ⌘A there selects the whole window (scrollback included), the paste lands on
    /// the command line, and nothing replaces the text, so HotkeyAI stays out of them.
    nonisolated static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "com.github.wez.wezterm", "org.alacritty", "co.zeit.hyper",
    ]

    nonisolated static func isTerminal(bundleID: String?) -> Bool {
        bundleID.map(terminalBundleIDs.contains) ?? false
    }

    /// Wait until the user lets go of ⌃⌥⇧⌘, otherwise they would mix into our ⌘C.
    /// False on timeout or when the action is cancelled.
    static func waitForModifierRelease(timeout: TimeInterval = 2.0) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let mask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        while Date() < deadline, !Task.isCancelled {
            if CGEventSource.flagsState(.combinedSessionState).intersection(mask).isEmpty { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    /// A pause that cancelling the action doesn't cut short (`Task.sleep` would end at once).
    static func pause(_ seconds: TimeInterval) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.resume() }
        }
    }

    static func pressCommand(_ char: Character, fallback: Int) {
        let key = KeyNames.keyCode(for: char, fallback: fallback)
        let source = CGEventSource(stateID: .combinedSessionState)
        let cmd = CGKeyCode(kVK_Command)
        let events: [(CGKeyCode, Bool, CGEventFlags)] = [
            (cmd, true, .maskCommand), (key, true, .maskCommand),
            (key, false, .maskCommand), (cmd, false, []),
        ]
        for (code, down, flags) in events {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    /// Waits for the pasteboard to change after a copy and returns its text. With `settle`, it
    /// then waits until the pasteboard has been quiet that long and takes the last text: a late
    /// answer to an earlier ⌘C arrives first, the answer to ours right after it.
    private static func waitForCopiedText(after changeCount: Int, timeout: TimeInterval,
                                          settle: TimeInterval = 0) async -> String? {
        let pb = NSPasteboard.general
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !Task.isCancelled {
            await pause(0.03)
            guard pb.changeCount != changeCount else { continue }
            // Give the source app a moment to finish writing all types.
            await pause(0.03)
            var seen = pb.changeCount
            var quietSince = Date()
            let settleDeadline = Date().addingTimeInterval(settle * 4)
            while Date().timeIntervalSince(quietSince) < settle, Date() < settleDeadline, !Task.isCancelled {
                await pause(0.03)
                if pb.changeCount != seen { seen = pb.changeCount; quietSince = Date() }
            }
            if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return s
            }
            return nil
        }
        return nil
    }

    /// Copies text from the frontmost app according to `mode`; nil if there is none or the
    /// action was cancelled. The caller is responsible for snapshotting/restoring the pasteboard.
    static func copyText(mode: CaptureMode) async -> Capture? {
        let pb = NSPasteboard.general
        if mode != .all {
            pb.clearContents()
            let count = pb.changeCount
            pressCommand("c", fallback: kVK_ANSI_C)
            if let text = await waitForCopiedText(after: count, timeout: 0.4) {
                return Capture(text: text, afterSelectAll: false)
            }
            if mode == .selection { return nil }
        }
        // The ⌘C above may still be answered after our ⌘A: let the copy settle and take the last text.
        let settle: TimeInterval = mode == .all ? 0 : 0.25
        for _ in 0..<2 {
            guard !Task.isCancelled else { return nil }
            pb.clearContents()
            let count = pb.changeCount
            pressCommand("a", fallback: kVK_ANSI_A)
            await pause(0.06)
            pressCommand("c", fallback: kVK_ANSI_C)
            if let text = await waitForCopiedText(after: count, timeout: 0.6, settle: settle) {
                return Capture(text: text, afterSelectAll: mode != .all)
            }
        }
        return nil
    }

    /// True when something other than `text` was put on the pasteboard after `changeCount`.
    /// A late second write of the same text by the source app doesn't count.
    nonisolated static func userCopied(since changeCount: Int, besides text: String,
                                       on pb: NSPasteboard = .general) -> Bool {
        pb.changeCount != changeCount && pb.string(forType: .string) != text
    }

    /// True when, after a copy made with ⌘A, a longer text that contains the captured one arrived:
    /// the app answered the first ⌘C (the selection) late and copied the whole field after it.
    /// The whole field is selected then, so pasting a result made from the selection would replace it all.
    nonisolated static func lateWholeFieldCopy(since changeCount: Int, captured text: String,
                                               on pb: NSPasteboard = .general) -> Bool {
        guard pb.changeCount != changeCount, let now = pb.string(forType: .string) else { return false }
        return now != text && now.contains(text)
    }

    /// The window of process `pid` that is in front (window server ID); nil if the list isn't available.
    /// Window titles need Screen Recording permission, so tabs inside one window look the same.
    nonisolated static func frontWindow(of pid: pid_t) -> CGWindowID? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        let window = list.first { info in
            (info[kCGWindowOwnerPID as String] as? Int) == Int(pid) && (info[kCGWindowLayer as String] as? Int) == 0
        }
        return (window?[kCGWindowNumber as String] as? Int).map { CGWindowID($0) }
    }

    /// Replaces the current selection in the frontmost app with `text`.
    static func paste(_ text: String) async {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        // It is there only for the ⌘V: keep it out of clipboard managers' history.
        pb.setData(Data(), forType: .transient)
        await pause(0.05)
        pressCommand("v", fallback: kVK_ANSI_V)
        // Apps read the pasteboard asynchronously; wait before restoring it.
        await pause(0.45)
    }
}
