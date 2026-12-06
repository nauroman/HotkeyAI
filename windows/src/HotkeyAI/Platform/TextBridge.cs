using System.Runtime.InteropServices;
using HotkeyAI.Native;

namespace HotkeyAI.Platform;

/// Talks to the focused app through synthetic Ctrl+A / Ctrl+C / Ctrl+V (SendInput).
/// Windows needs no permission for this, but it won't deliver keys from a normal app to an
/// app running as administrator.
internal static class TextBridge
{
    private const ushort VK_CONTROL = 0x11;
    private const ushort VK_A = 0x41, VK_C = 0x43, VK_V = 0x56;
    /// An unassigned virtual key: pressing it changes nothing anywhere (AutoHotkey uses the same trick).
    private const ushort VK_MASK = 0xE8;

    private static readonly int[] HeldKeys = [0x10, 0x11, 0x12, 0x5B, 0x5C]; // Shift, Ctrl, Alt, left/right Win

    private static bool IsDown(int vk) => (Win32.GetAsyncKeyState(vk) & 0x8000) != 0;

    /// Waits until the user lets go of the shortcut, otherwise its keys would mix into our Ctrl+C
    /// (and a still-held letter would auto-repeat into the field). False on timeout or cancel.
    public static async Task<bool> WaitForShortcutReleaseAsync(uint triggerKey, TimeSpan? timeout = null,
        CancellationToken ct = default)
    {
        var deadline = DateTime.UtcNow + (timeout ?? TimeSpan.FromSeconds(2));
        while (DateTime.UtcNow < deadline && !ct.IsCancellationRequested)
        {
            if (!HeldKeys.Any(IsDown) && (triggerKey == 0 || !IsDown((int)triggerKey))) return true;
            await Task.Delay(20);
        }
        return false;
    }

    private static Win32.INPUT Key(ushort vk, bool down) => new()
    {
        type = Win32.INPUT_KEYBOARD,
        U = new Win32.InputUnion
        {
            ki = new Win32.KEYBDINPUT
            {
                wVk = vk,
                wScan = (ushort)Win32.MapVirtualKey(vk, Win32.MAPVK_VK_TO_VSC),
                dwFlags = down ? 0 : Win32.KEYEVENTF_KEYUP,
            },
        },
    };

    private static void Send(params Win32.INPUT[] inputs) =>
        Win32.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Win32.INPUT>());

    public static void PressCtrl(ushort vk) =>
        Send(Key(VK_CONTROL, true), Key(vk, true), Key(vk, false), Key(VK_CONTROL, false));

    public static void SendMaskKey() => Send(Key(VK_MASK, true), Key(VK_MASK, false));

    /// What `CopyTextAsync` copied. `AfterSelectAll`: the text came from Ctrl+A Ctrl+C after a Ctrl+C
    /// that went unanswered; if that Ctrl+C is answered late, see `LateWholeFieldCopy`.
    public sealed record Capture(string Text, bool AfterSelectAll);

    /// Waits for the clipboard to change after a copy and returns its text. Keeps polling after
    /// the first change: some apps empty the clipboard and fill it in separate steps. With
    /// `settleMs`, it then waits until the clipboard has been quiet that long and takes the last
    /// text: a late answer to an earlier Ctrl+C arrives first, the answer to ours right after it.
    private static async Task<string?> WaitForCopiedTextAsync(uint sequence, int timeoutMs, int settleMs = 0,
        CancellationToken ct = default)
    {
        var deadline = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        var changed = false;
        while (DateTime.UtcNow < deadline && !ct.IsCancellationRequested)
        {
            await Task.Delay(30);
            if (!changed)
            {
                if (ClipboardService.SequenceNumber == sequence) continue;
                changed = true;
                // Give the source app a moment to finish writing all formats.
                await Task.Delay(30);
            }
            var text = ClipboardService.GetText();
            if (string.IsNullOrWhiteSpace(text)) continue;
            return settleMs > 0 ? await SettleAsync(text, settleMs, ct) : text;
        }
        return null;
    }

    private static async Task<string> SettleAsync(string text, int settleMs, CancellationToken ct)
    {
        var seen = ClipboardService.SequenceNumber;
        var quietSince = DateTime.UtcNow;
        var limit = DateTime.UtcNow.AddMilliseconds(settleMs * 4);
        while ((DateTime.UtcNow - quietSince).TotalMilliseconds < settleMs && DateTime.UtcNow < limit
               && !ct.IsCancellationRequested)
        {
            await Task.Delay(30);
            if (ClipboardService.SequenceNumber == seen) continue;
            seen = ClipboardService.SequenceNumber;
            quietSince = DateTime.UtcNow;
        }
        return ClipboardService.GetText() is { } last && !string.IsNullOrWhiteSpace(last) ? last : text;
    }

    /// Copies text from the focused app according to `mode`; null if there is none or the action
    /// was cancelled. The caller is responsible for taking and restoring the clipboard snapshot.
    public static async Task<Capture?> CopyTextAsync(CaptureMode mode, CancellationToken ct = default)
    {
        if (mode != CaptureMode.All)
        {
            ClipboardService.Clear();
            var sequence = ClipboardService.SequenceNumber;
            PressCtrl(VK_C);
            // Code editors copy the whole current line when nothing is selected; that isn't a selection.
            if (await WaitForCopiedTextAsync(sequence, 400, ct: ct) is { } selected && !ClipboardService.IsEditorLineCopy())
                return new(selected, AfterSelectAll: false);
            if (mode == CaptureMode.Selection) return null;
        }
        // The Ctrl+C above may still be answered after our Ctrl+A: let the copy settle and take the last text.
        var settleMs = mode == CaptureMode.All ? 0 : 250;
        for (var attempt = 0; attempt < 2; attempt++)
        {
            if (ct.IsCancellationRequested) return null;
            ClipboardService.Clear();
            var sequence = ClipboardService.SequenceNumber;
            PressCtrl(VK_A);
            await Task.Delay(60);
            PressCtrl(VK_C);
            if (await WaitForCopiedTextAsync(sequence, 600, settleMs, ct) is { } text)
                return new(text, AfterSelectAll: mode != CaptureMode.All);
        }
        return null;
    }

    /// True when, after a copy made with Ctrl+A, a longer text that contains the captured one arrived:
    /// the app answered the first Ctrl+C (the selection) late and copied the whole field after it.
    /// The whole field is selected then, so pasting a result made from the selection would replace it all.
    public static bool LateWholeFieldCopy(uint sequence, string captured) =>
        ClipboardService.SequenceNumber != sequence && ClipboardService.GetText() is { } now
        && now != captured && now.Contains(captured, StringComparison.Ordinal);

    /// Replaces the current selection in the focused app with `text`. Returns false when the
    /// clipboard couldn't be used, so nothing (or the wrong text) would have been pasted.
    public static async Task<bool> PasteAsync(string text)
    {
        if (!ClipboardService.SetText(text, transient: true)) return false;
        await Task.Delay(50);
        PressCtrl(VK_V);
        // Apps read the clipboard asynchronously; wait before restoring it.
        await Task.Delay(450);
        return true;
    }
}
