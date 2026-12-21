namespace HotkeyAI.Core;

/// Decisions about the window HotkeyAI types into. The window calls live in the app; the rules
/// live here so the unit tests can check them on any OS.
public static class WindowRules
{
    /// Window classes of terminals. There Ctrl+C stops the running program or discards the line being
    /// typed, Ctrl+A can select the whole scrollback, and the paste lands on the command line (the
    /// classic console runs each pasted line), so HotkeyAI stays out of them.
    public static readonly IReadOnlySet<string> TerminalClasses = new HashSet<string>(StringComparer.Ordinal)
    {
        "CASCADIA_HOSTING_WINDOW_CLASS", // Windows Terminal
        "ConsoleWindowClass", // Command Prompt and PowerShell in the classic console
        "mintty", // Git Bash, Cygwin, MSYS2
        "VirtualConsoleClass", // ConEmu, Cmder
        "PuTTY",
    };

    /// Terminals whose window class doesn't tell: Electron apps share Chrome's, and Alacritty, Rio and
    /// Warp have a class of their toolkit's. Program names without ".exe".
    public static readonly IReadOnlySet<string> TerminalPrograms = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "alacritty", "wezterm-gui", "hyper", "tabby", "warp", "rio", "kitty", "contour",
    };

    public static bool IsTerminal(string windowClass, string? program = null) =>
        TerminalClasses.Contains(windowClass) || (program is not null && TerminalPrograms.Contains(program));

    /// Whether a window title still names the same tab or document. Browsers, chat apps and editors
    /// put the tab, channel or file in the title, so a different title means the user moved on.
    /// Numbers and marks that change by themselves (unread counts, "*" or "●" for unsaved changes) don't count.
    public static bool SameTitle(string before, string after) => Normalize(before) == Normalize(after);

    private static string Normalize(string title)
    {
        var kept = new string(title.Where(c => !char.IsDigit(c) && !"*●•()[]".Contains(c)).ToArray());
        return string.Join(' ', kept.Split(' ', StringSplitOptions.RemoveEmptyEntries));
    }
}
