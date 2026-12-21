using HotkeyAI.Core.Providers;
using HotkeyAI.Native;
using HotkeyAI.Platform;

namespace HotkeyAI;

/// Runs an action on the text in the focused field: copy → AI → paste, restoring the clipboard.
internal sealed class ActionRunner(AppModel model, Hud hud, ForegroundTracker tracker)
{
    private string? _runningActionName;

    public string? RunningActionName
    {
        get => _runningActionName;
        private set
        {
            _runningActionName = value;
            RunningChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    public event EventHandler? RunningChanged;

    private CancellationTokenSource? _cancel;
    private Guid? _runningActionId;

    public void Perform(Guid actionId)
    {
        // The same shortcut again while its action runs: stop it.
        if (_runningActionId == actionId)
        {
            Cancel();
            return;
        }
        if (model.Actions.FirstOrDefault(a => a.Id == actionId) is { } action) Perform(action);
    }

    /// Stops the running action. It puts the clipboard back and leaves the text as it was.
    public void Cancel() => _cancel?.Cancel();

    /// From the tray menu: the taskbar is active now, so go back to the window the user was in.
    public void PerformFromMenu(HotkeyAction action)
    {
        var target = tracker.LastExternalWindow;
        if (target != IntPtr.Zero && Win32.IsWindow(target)) Win32.SetForegroundWindow(target);
        Perform(action, TimeSpan.FromMilliseconds(250));
    }

    public async void Perform(HotkeyAction action, TimeSpan delay = default)
    {
        if (RunningActionName is { } running)
        {
            hud.Show($"Still working on “{running}”. To stop it, press its shortcut again or choose Cancel in the menu.",
                HudStyle.Info, TimeSpan.FromSeconds(3));
            return;
        }
        using var cancel = new CancellationTokenSource();
        _cancel = cancel;
        _runningActionId = action.Id;
        RunningActionName = action.Name;
        try
        {
            if (delay > TimeSpan.Zero) await Task.Delay(delay);
            await RunAsync(action, cancel.Token);
        }
        catch (Exception e)
        {
            Log.Error("Running an action", e);
            hud.Show("Something went wrong. Your text was not changed.", HudStyle.Error);
        }
        finally
        {
            _cancel = null;
            _runningActionId = null;
            RunningActionName = null;
        }
    }

    private void ShowCancelled() => hud.Show("Cancelled. Your text was not changed.", HudStyle.Info);

    private async Task RunAsync(HotkeyAction action, CancellationToken ct)
    {
        if (ct.IsCancellationRequested)
        {
            ShowCancelled();
            return;
        }
        var target = WindowInfo.ForegroundRoot();
        if (WindowRules.IsTerminal(WindowInfo.ClassName(target), WindowInfo.ProgramName(target)))
        {
            hud.Show("HotkeyAI doesn't work in terminals: there Ctrl+C would stop the running program.",
                HudStyle.Info, TimeSpan.FromSeconds(4));
            return;
        }
        if (!await TextBridge.WaitForShortcutReleaseAsync(action.Shortcut?.Key ?? 0, ct: ct))
        {
            if (ct.IsCancellationRequested) ShowCancelled();
            else hud.Show("Release the shortcut keys to start.", HudStyle.Info);
            return;
        }
        var source = WindowInfo.ForegroundRoot();
        var sourceTitle = WindowInfo.Title(source);
        if (ClipboardService.Take() is not { } snapshot)
        {
            hud.Show("Another app is using the clipboard. Try again in a moment.", HudStyle.Info);
            return;
        }

        var capture = await TextBridge.CopyTextAsync(action.CaptureMode, ct);
        if (capture is null || ct.IsCancellationRequested)
        {
            ClipboardService.Restore(snapshot);
            if (ct.IsCancellationRequested)
                ShowCancelled();
            else if (source != IntPtr.Zero && WindowInfo.IsElevated(source))
                hud.Show("This window belongs to an app running as administrator, and Windows doesn't let HotkeyAI type into it.",
                    HudStyle.Info, TimeSpan.FromSeconds(6));
            else
                hud.Show(action.CaptureMode == CaptureMode.Selection ? "Select some text first." : "No text found in the current field.",
                    HudStyle.Info);
            return;
        }
        var text = capture.Text;
        // The clipboard as the copy left it. The AI can take minutes, and the user may copy
        // something else meanwhile: that, not the older snapshot, is what to leave on the clipboard.
        var copied = ClipboardService.SequenceNumber;
        hud.Show(action.WebSearch ? $"{action.Name}: searching the web…" : $"{action.Name}…", HudStyle.Progress);

        try
        {
            var result = await model.TransformAsync(text, action, ct);
            ct.ThrowIfCancellationRequested();
            if (capture.AfterSelectAll && TextBridge.LateWholeFieldCopy(copied, text))
            {
                LeaveOnClipboard(result, "The app was slow to copy, so nothing was replaced.");
                return;
            }
            if (UserCopiedSince(copied, text)) snapshot = ClipboardService.Take() ?? snapshot;
            // Ctrl+V would mix with keys the user is holding (Ctrl+Shift+V pastes differently, Win+Ctrl+V
            // opens the sound settings), so wait for them to be released.
            if (!await TextBridge.WaitForShortcutReleaseAsync(0, TimeSpan.FromSeconds(3), ct))
            {
                ct.ThrowIfCancellationRequested();
                LeaveOnClipboard(result, "Keys were held down, so nothing was replaced.");
                return;
            }
            // Don't paste into another window or tab; leave the result on the clipboard instead.
            var now = WindowInfo.ForegroundRoot();
            if (now != source || !WindowRules.SameTitle(sourceTitle, WindowInfo.Title(now)))
            {
                LeaveOnClipboard(result, "The active window or tab changed, so nothing was replaced.");
                return;
            }
            if (!await TextBridge.PasteAsync(result))
            {
                ClipboardService.Restore(snapshot);
                hud.Show("Another app is using the clipboard, so the result couldn't be pasted. Your text was not changed.",
                    HudStyle.Error);
                return;
            }
            if (ClipboardService.Restore(snapshot))
                hud.Show("Done", HudStyle.Success, TimeSpan.FromSeconds(1));
            else
                hud.Show("Done. Another app was using the clipboard, so what you had copied before couldn't be put back.",
                    HudStyle.Info, TimeSpan.FromSeconds(5));
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            if (!UserCopiedSince(copied, text)) ClipboardService.Restore(snapshot);
            ShowCancelled();
        }
        catch (Exception e)
        {
            if (!UserCopiedSince(copied, text)) ClipboardService.Restore(snapshot);
            if (e is not AIException) Log.Error($"Action “{action.Name}”", e);
            hud.Show(Errors.FriendlyMessage(e) + " Your text was not changed.", HudStyle.Error);
        }
    }

    /// True when something other than the copied text was put on the clipboard after the copy.
    /// A late second write of the same text by the source app doesn't count.
    private static bool UserCopiedSince(uint sequence, string text) =>
        ClipboardService.SequenceNumber != sequence && ClipboardService.GetText() != text;

    private void LeaveOnClipboard(string result, string reason)
    {
        if (ClipboardService.SetText(result, transient: false))
            hud.Show(reason + " The result is on the clipboard.", HudStyle.Info, TimeSpan.FromSeconds(5));
        else
            hud.Show(reason + " Another app is using the clipboard, so the result couldn't be kept there either. Try again.",
                HudStyle.Error);
    }
}
