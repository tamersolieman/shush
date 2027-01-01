using System.Drawing;
using System.Windows.Forms;

namespace Shush.Core.Core;

/// <summary>The icon by the clock, which keeps Shush at hand after its window is closed.</summary>
public sealed class TrayIcon : IDisposable
{
    private readonly NotifyIcon _icon = new();

    public TrayIcon(string iconPath, IReadOnlyList<(string Title, Action Action)> items, Action open)
    {
        _icon.Icon = new Icon(iconPath);
        _icon.Text = "Shush";
        var menu = new ContextMenuStrip();
        foreach (var (title, action) in items) menu.Items.Add(title, null, (_, _) => action());
        _icon.ContextMenuStrip = menu;
        _icon.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) open(); };
        _icon.Visible = true;
    }

    public void Notify(string title, string message) => _icon.ShowBalloonTip(5000, title, message, ToolTipIcon.None);

    public void Dispose()
    {
        _icon.Visible = false;
        _icon.Dispose();
    }
}
