using System.Drawing;
using System.Drawing.Drawing2D;
using HotkeyAI.Native;
using HotkeyAI.Platform;
using Forms = System.Windows.Forms;

namespace HotkeyAI;

/// The notification-area icon (the Windows counterpart of the Mac menu bar icon) and its menu.
internal sealed class TrayIcon : IDisposable
{
    private readonly Forms.NotifyIcon _icon = new();
    private readonly AppModel _model;
    private readonly ActionRunner _runner;
    private readonly MessageWindow _owner;
    private readonly Action _openSettings;
    private readonly Action _quit;
    private Icon? _current;
    private bool _busy;

    public TrayIcon(AppModel model, ActionRunner runner, MessageWindow owner, Action openSettings, Action quit)
    {
        _model = model;
        _runner = runner;
        _owner = owner;
        _openSettings = openSettings;
        _quit = quit;
        _icon.MouseUp += (_, e) =>
        {
            if (e.Button == Forms.MouseButtons.Right) ShowMenu();
        };
        _icon.MouseClick += (_, e) =>
        {
            if (e.Button == Forms.MouseButtons.Left) _openSettings();
        };
        runner.RunningChanged += (_, _) => SetBusy(runner.RunningActionName is not null);
        UpdateIcon();
        _icon.Visible = true;
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        UpdateIcon();
    }

    private void UpdateIcon()
    {
        var size = Forms.SystemInformation.SmallIconSize.Width;
        var previous = _current;
        _current = TrayGlyph.Create(size, _busy);
        _icon.Icon = _current;
        var name = _runner.RunningActionName;
        _icon.Text = name is null ? "HotkeyAI" : Truncate($"HotkeyAI — {name}…", 127);
        if (previous is not null)
        {
            Win32.DestroyIcon(previous.Handle);
            previous.Dispose();
        }
    }

    private static string Truncate(string s, int max) => s.Length <= max ? s : s[..(max - 1)] + "…";

    private void ShowMenu()
    {
        var menu = Win32.CreatePopupMenu();
        var actions = _model.Actions.Where(a => a.Enabled).ToList();
        try
        {
            foreach (var item in TrayMenu.Build(actions, _runner.RunningActionName))
            {
                if (item.IsSeparator)
                {
                    Win32.AppendMenu(menu, Win32.MF_SEPARATOR, UIntPtr.Zero, null);
                    continue;
                }
                Win32.AppendMenu(menu, item.Enabled ? Win32.MF_STRING : Win32.MF_STRING | Win32.MF_GRAYED, (UIntPtr)(uint)item.Command, item.Label);
                if (item.IsDefault) Win32.SetMenuDefaultItem(menu, (uint)item.Command, 0);
            }

            Win32.GetCursorPos(out var point);
            // The documented way to make a notification-icon menu close when the user clicks elsewhere.
            Win32.SetForegroundWindow(_owner.Handle);
            var command = Win32.TrackPopupMenuEx(menu, Win32.TPM_RETURNCMD | Win32.TPM_RIGHTBUTTON | Win32.TPM_BOTTOMALIGN | Win32.TPM_RIGHTALIGN,
                point.X, point.Y, _owner.Handle, IntPtr.Zero);
            Win32.PostMessage(_owner.Handle, Win32.WM_NULL, IntPtr.Zero, IntPtr.Zero);

            switch (command)
            {
                case TrayMenu.Settings: _openSettings(); break;
                case TrayMenu.About: WindowInfo.OpenUrl(TrayMenu.ProjectPageUrl); break;
                case TrayMenu.Cancel: _runner.Cancel(); break;
                case TrayMenu.Quit: _quit(); break;
                case >= TrayMenu.FirstAction when command - TrayMenu.FirstAction < actions.Count:
                    _runner.PerformFromMenu(actions[command - TrayMenu.FirstAction]);
                    break;
            }
        }
        finally
        {
            Win32.DestroyMenu(menu);
        }
    }

    public void Dispose()
    {
        _icon.Visible = false;
        _icon.Dispose();
        if (_current is not null)
        {
            Win32.DestroyIcon(_current.Handle);
            _current.Dispose();
        }
    }
}

/// The app icon, docs/icon.svg (drawn for the Mac in Sources/HotkeyAI/IconArt.swift): a violet
/// keycap with a cream sparkle, drawn with GDI+ at the tray's pixel size. In color, like the other
/// icons in the notification area; it reads on light and dark taskbars alike. `busy` swaps the
/// sparkle for three dots.
internal static class TrayGlyph
{
    private static readonly Color Face = Color.FromArgb(0x5B, 0x3D, 0xF0);
    private static readonly Color Edge = Color.FromArgb(0x32, 0x1D, 0x94);
    private static readonly Color Legend = Color.FromArgb(0xFC, 0xF8, 0xF0);

    public static Icon Create(int size, bool busy)
    {
        using var bitmap = new Bitmap(size, size);
        using (var g = Graphics.FromImage(bitmap))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);
            // One pixel of margin at 16-32 pixels, as other notification-area icons have.
            var margin = Math.Max(1, (int)Math.Round(size / 32.0));
            Draw(g, margin, size - 2 * margin, busy);
        }
        return Icon.FromHandle(bitmap.GetHicon());
    }

    /// Draws the keycap into the square at (`origin`, `origin`) of side `side`. docs/icon.svg's
    /// coordinates (466 units) point down, like GDI+'s.
    public static void Draw(Graphics g, float origin, float side, bool busy)
    {
        var k = side / 466f;
        PointF P(float x, float y) => new(origin + x * k, origin + y * k);

        using var edge = new GraphicsPath();
        edge.AddLine(P(0, 350), P(466, 350));
        edge.AddLine(P(466, 350), P(466, 413));
        edge.AddBezier(P(466, 413), P(466, 443), P(444, 466), P(413, 466));
        edge.AddLine(P(413, 466), P(53, 466));
        edge.AddBezier(P(53, 466), P(22, 466), P(0, 443), P(0, 413));
        edge.CloseFigure();

        using var face = new GraphicsPath();
        face.AddLine(P(60, 0), P(406, 0));
        face.AddBezier(P(406, 0), P(440, 0), P(466, 26), P(466, 60));
        face.AddLine(P(466, 60), P(466, 381));
        face.AddBezier(P(466, 381), P(466, 412), P(445, 434), P(414, 434));
        face.AddLine(P(414, 434), P(52, 434));
        face.AddBezier(P(52, 434), P(21, 434), P(0, 412), P(0, 381));
        face.AddLine(P(0, 381), P(0, 60));
        face.AddBezier(P(0, 60), P(0, 26), P(26, 0), P(60, 0));
        face.CloseFigure();

        using (var brush = new SolidBrush(Edge)) g.FillPath(brush, edge);
        using (var brush = new SolidBrush(Face)) g.FillPath(brush, face);

        using var legend = new SolidBrush(Legend);
        if (busy)
        {
            const float r = 34;
            foreach (var x in new[] { 133f, 233f, 333f })
            {
                var c = P(x, 217);
                g.FillEllipse(legend, c.X - r * k, c.Y - r * k, 2 * r * k, 2 * r * k);
            }
        }
        else
        {
            using var sparkle = new GraphicsPath();
            sparkle.AddBezier(P(232.5f, 69.5f), P(247.7f, 151.6f), P(306.3f, 212.4f), P(389.5f, 225.7f));
            sparkle.AddBezier(P(389.5f, 225.7f), P(309.8f, 237.8f), P(248, 295.4f), P(232.5f, 376));
            sparkle.AddBezier(P(232.5f, 376), P(218.5f, 295.8f), P(154.2f, 237.7f), P(75, 225.7f));
            sparkle.AddBezier(P(75, 225.7f), P(158, 213.7f), P(218.3f, 151.2f), P(232.5f, 69.5f));
            sparkle.CloseFigure();
            g.FillPath(legend, sparkle);
        }
    }
}
