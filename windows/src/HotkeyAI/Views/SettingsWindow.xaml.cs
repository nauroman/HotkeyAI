using System.ComponentModel;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using HotkeyAI.Core.Providers;
using HotkeyAI.Native;

namespace HotkeyAI.Views;

public enum SettingsTab { Actions, Providers, General }

public partial class SettingsWindow : Window
{
    /// Where the window was last closed: "left,top,right,bottom,maximized", the Win32 normal position.
    private const string PlacementKey = "settingsWindowPlacement";
    private readonly IValueStore _values;
    private readonly (Win32.RECT Normal, bool Maximized)? _saved;

    internal SettingsWindow(AppModel model)
    {
        InitializeComponent();
        _values = model;
        _saved = ReadPlacement(_values.GetValue(PlacementKey));
        if (_saved is not null) WindowStartupLocation = WindowStartupLocation.Manual;
        ActionsPage.Attach(model);
        ProvidersPage.Attach(model);
        GeneralPage.Attach(model);
    }

    internal void SelectTab(SettingsTab tab) => Tabs.SelectedItem = tab switch
    {
        SettingsTab.Providers => ProvidersTab,
        SettingsTab.General => GeneralTab,
        _ => ActionsTab,
    };

    // The window opens where and as large as the user left it, like the Mac's Settings window (its
    // frame autosave). SetWindowPlacement moves a place that is no longer on any screen back onto one.

    private static (Win32.RECT, bool)? ReadPlacement(string? value)
    {
        if (value?.Split(',') is not [var left, var top, var right, var bottom, var maximized]) return null;
        static int? Number(string s) => int.TryParse(s, NumberStyles.Integer, CultureInfo.InvariantCulture, out var n) ? n : null;
        if (Number(left) is not { } l || Number(top) is not { } t || Number(right) is not { } r || Number(bottom) is not { } b) return null;
        if (r - l < 200 || b - t < 200) return null;
        return (new Win32.RECT { Left = l, Top = t, Right = r, Bottom = b }, maximized == "1");
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        if (_saved is not { } saved) return;
        var placement = new Win32.WINDOWPLACEMENT
        {
            length = Marshal.SizeOf<Win32.WINDOWPLACEMENT>(),
            showCmd = saved.Maximized ? Win32.SW_SHOWMAXIMIZED : Win32.SW_SHOWNORMAL,
            rcNormalPosition = saved.Normal,
        };
        Win32.SetWindowPlacement(new WindowInteropHelper(this).Handle, ref placement);
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        if (e.Cancel) return;
        var placement = new Win32.WINDOWPLACEMENT { length = Marshal.SizeOf<Win32.WINDOWPLACEMENT>() };
        if (!Win32.GetWindowPlacement(new WindowInteropHelper(this).Handle, ref placement)) return;
        var r = placement.rcNormalPosition;
        var maximized = placement.showCmd == Win32.SW_SHOWMAXIMIZED ? "1" : "0";
        _values.SetValue(PlacementKey, string.Create(CultureInfo.InvariantCulture, $"{r.Left},{r.Top},{r.Right},{r.Bottom},{maximized}"));
    }
}
