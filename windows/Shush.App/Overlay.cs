using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Shush.Core.Support;
using Windows.Graphics;
using WinRT.Interop;

namespace Shush.App;

/// <summary>
/// A small window that floats over other apps without taking focus from them, as the HUD does.
/// </summary>
internal sealed class Overlay
{
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")]
    private static extern nint GetWindowLongPtr(nint window, int index);

    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")]
    private static extern nint SetWindowLongPtr(nint window, int index, nint value);

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint window);

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out Point point);

    [StructLayout(LayoutKind.Sequential)]
    private struct Point
    {
        public int X, Y;
    }

    private readonly nint _handle;
    public Window Window { get; } = new();
    private bool _closed;

    public Overlay(FrameworkElement content)
    {
        content.RequestedTheme = Settings.Shared.Appearance switch
        {
            AppearanceMode.Light => ElementTheme.Light,
            AppearanceMode.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
        content.FlowDirection = L.Direction;
        Window.Content = content;
        Window.Closed += (_, _) => _closed = true;

        _handle = WindowNative.GetWindowHandle(Window);
        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsResizable = false;
        presenter.IsMinimizable = false;
        presenter.IsMaximizable = false;
        presenter.SetBorderAndTitleBar(true, false);
        Window.AppWindow.SetPresenter(presenter);
        Window.AppWindow.IsShownInSwitchers = false;
        // WS_EX_NOACTIVATE and WS_EX_TOOLWINDOW.
        SetWindowLongPtr(_handle, -20, GetWindowLongPtr(_handle, -20) | 0x08000000 | 0x00000080);
    }

    /// <summary>Bottom centre, above the taskbar and the HUD; or beside the pointer.</summary>
    public void Show(int width, int height, bool atPointer = false)
    {
        var scale = GetDpiForWindow(_handle) / 96.0;
        int w = (int)(width * scale), h = (int)(height * scale);
        var area = DisplayArea.Primary.WorkArea;
        var x = area.X + (area.Width - w) / 2;
        var y = area.Y + area.Height - h - (int)(190 * scale);
        if (atPointer && GetCursorPos(out var pointer))
        {
            area = DisplayArea.GetFromPoint(new PointInt32(pointer.X, pointer.Y), DisplayAreaFallback.Nearest).WorkArea;
            x = Math.Clamp(pointer.X - w / 2, area.X + 8, Math.Max(area.X + 8, area.X + area.Width - w - 8));
            y = pointer.Y + (int)(16 * scale);
            if (y + h > area.Y + area.Height) y = Math.Max(area.Y + 8, pointer.Y - h - (int)(16 * scale));
        }
        Window.AppWindow.MoveAndResize(new RectInt32(x, y, w, h));
        Window.AppWindow.Show(false);
    }

    public void Close()
    {
        if (_closed) return;
        _closed = true;
        Window.Close();
    }
}
