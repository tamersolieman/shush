using System;
using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Shush.Core.Core;
using Shush.Core.Support;
using WinRT.Interop;

namespace Shush.App;

/// <summary>
/// Port of HUDPanel.swift/HUDView.swift — the floating "you're dictating" indicator, shown
/// while <see cref="DictationController.State"/> isn't <c>Idle</c> and hidden otherwise
/// (including once an Error auto-reverts to Idle after DictationController's own 3s timeout —
/// see <c>DictationController.Fail</c>).
///
/// The single most important property here, called out explicitly in HUDPanel.swift's own doc
/// comment, is that this window must never become active/focused: if it did, whatever text
/// field the user was dictating into would lose focus and <c>TextInjector</c> would have
/// nothing left to inject into. WinUI 3 has no direct equivalent of AppKit's
/// <c>.nonactivatingPanel</c> style mask, so this is done two ways that overlap deliberately
/// (belt-and-suspenders, since this is the one thing that must not silently fail):
///
/// 1. The window is never shown via the normal <see cref="Window.Activate"/> — that path is
///    what would give it focus. Instead it's shown/hidden via
///    <see cref="AppWindow.Show(bool)"/>/<see cref="AppWindow.Hide"/> directly against its
///    underlying <see cref="AppWindow"/>, passing <c>activateWindow: false</c>
///    (<see cref="Microsoft.UI.Windowing.AppWindow"/> — confirmed via Microsoft Learn's
///    AppWindow.Show reference: the parameterless <c>Show()</c> "shows the window and
///    activates it", while <c>Show(bool activateWindow)</c> exists precisely to show without
///    activating).
/// 2. As a second, OS-level guarantee, the underlying HWND (obtained via
///    <see cref="WindowNative.GetWindowHandle"/>) gets <c>WS_EX_NOACTIVATE</c> (never becomes
///    the foreground/active window in response to a click) and <c>WS_EX_TOOLWINDOW</c> (no
///    taskbar button, excluded from Alt+Tab) added to its extended style via
///    <c>GetWindowLongPtr</c>/<c>SetWindowLongPtr</c> on <c>GWL_EXSTYLE</c> — the standard
///    Win32 pattern for a non-activating always-on-top tool window, applied once right after
///    the native window is created (before it's ever shown).
///
/// <b>Confidence/verification note</b>: this environment can't interactively bring up the app
/// (see the launch-check note in the task report) or a live display to click around and
/// confirm focus never moves, so this has been verified by code review against Microsoft's own
/// AppWindow.Show(bool) documentation and the well-established WS_EX_NOACTIVATE Win32 pattern,
/// not by observing it run. Both mechanisms are independently well-documented and widely used
/// for exactly this "non-activating overlay" scenario, but the combination hasn't been
/// exercised on an actual display in this session.
///
/// Positioned bottom-center of the primary display's work area (mirrors
/// <c>HUDPanel.reposition()</c>'s "just above the Dock, horizontally centered" — the Windows
/// equivalent being "just above the taskbar", using <see cref="DisplayArea.WorkArea"/> which
/// already excludes the taskbar the way AppKit's <c>visibleFrame</c> excludes the Dock).
/// </summary>
public sealed partial class HudWindow : Window
{
    private const int GWL_EXSTYLE = -20;
    private const nint WS_EX_NOACTIVATE = 0x08000000;
    private const nint WS_EX_TOOLWINDOW = 0x00000080;

    private const int LogicalWidth = 420;
    private const int LogicalHeight = 76;

    /// <summary>Matches HUDPanel.reposition()'s "visible.minY + 96" gap above the Dock.</summary>
    private const int LogicalBottomGap = 96;

    private readonly DictationController _controller;
    private readonly nint _hwnd;
    private readonly AppWindow _appWindow;

    private DispatcherTimer? _pollTimer;

    public HudWindow(DictationController controller)
    {
        InitializeComponent();
        _controller = controller;

        _hwnd = WindowNative.GetWindowHandle(this);
        var windowId = Win32Interop.GetWindowIdFromWindow(_hwnd);
        _appWindow = AppWindow.GetFromWindowId(windowId);

        ApplyAppearance();
        ConfigurePresenter();
        ApplyNonActivatingStyle();

        Closed += HudWindow_Closed;
        _controller.StateChanged += Controller_StateChanged;
        Settings.Changed += Settings_Changed;

        UpdateVisibility();
    }

    /// <summary>See MainWindow's identical handler — Settings.Changed can fire off the UI
    /// thread in principle, so marshal before touching Content/RequestedTheme.</summary>
    private void Settings_Changed() => DispatcherQueue.TryEnqueue(ApplyAppearance);

    /// <summary>Same Settings.Appearance override MainWindow applies, so the HUD's DesignSystem
    /// tokens resolve against the user's forced light/dark choice rather than just the OS
    /// theme — this window has its own root, so it doesn't inherit MainWindow's override.
    /// Re-run on every Settings.Changed (not just at construction) so switching Appearance in
    /// Settings takes effect on the HUD immediately instead of only on the next app launch.</summary>
    private void ApplyAppearance()
    {
        if (Content is not FrameworkElement root) return;

        root.RequestedTheme = Settings.Shared.Appearance switch
        {
            AppearanceMode.Light => ElementTheme.Light,
            AppearanceMode.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
    }

    private void ConfigurePresenter()
    {
        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsResizable = false;
        presenter.IsMinimizable = false;
        presenter.IsMaximizable = false;
        presenter.SetBorderAndTitleBar(false, false);
        _appWindow.SetPresenter(presenter);

        // Belt-and-suspenders with WS_EX_TOOLWINDOW below for keeping this out of Alt+Tab/taskbar.
        _appWindow.IsShownInSwitchers = false;
    }

    private void ApplyNonActivatingStyle()
    {
        var exStyle = GetWindowLongPtr(_hwnd, GWL_EXSTYLE);
        exStyle |= WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW;
        SetWindowLongPtr(_hwnd, GWL_EXSTYLE, exStyle);
    }

    /// <summary>Parks the window just above the taskbar, horizontally centered on the primary
    /// display — same spot every time present() is called in HUDPanel.swift.</summary>
    private void Reposition()
    {
        var dpi = GetDpiForWindow(_hwnd);
        var scale = dpi / 96.0;
        var width = (int)Math.Round(LogicalWidth * scale);
        var height = (int)Math.Round(LogicalHeight * scale);
        var gap = (int)Math.Round(LogicalBottomGap * scale);

        var workArea = DisplayArea.Primary.WorkArea;
        var x = workArea.X + (workArea.Width - width) / 2;
        var y = workArea.Y + workArea.Height - height - gap;

        _appWindow.MoveAndResize(new RectInt32(x, y, width, height));
    }

    private void Controller_StateChanged()
    {
        // StateChanged can fire from the hotkey/audio-capture background threads (see
        // DictationController), so hop back to this window's UI thread before touching XAML —
        // same consideration DictionaryPage applies to DictionaryStore.Changed.
        DispatcherQueue.TryEnqueue(UpdateVisibility);
    }

    private void UpdateVisibility()
    {
        var isVisible = _controller.State != DictationController.DictationState.Idle;

        if (isVisible)
        {
            if (!_appWindow.IsVisible)
            {
                Reposition();
                _appWindow.Show(false); // Never activate - see class doc comment.
            }
            StartPolling();
        }
        else
        {
            StopPolling();
            if (_appWindow.IsVisible) _appWindow.Hide();
        }

        RefreshContent();
    }

    /// <summary>
    /// Ticks every 100ms while visible, mirroring HUDView's Waveform TimelineView poll and
    /// picking up live Transcript/Level changes that don't themselves raise StateChanged
    /// (ConsumeAsync updates Transcript continuously without touching State).
    /// </summary>
    private void StartPolling()
    {
        if (_pollTimer is not null) return;

        _pollTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
        _pollTimer.Tick += (_, _) => RefreshContent();
        _pollTimer.Start();
    }

    private void StopPolling()
    {
        if (_pollTimer is null) return;
        _pollTimer.Stop();
        _pollTimer = null;
    }

    private void RefreshContent()
    {
        var state = _controller.State;
        var isError = state == DictationController.DictationState.Error;

        LabelText.Text = LabelFor(state);

        // ClearValue restores the XAML-declared ThemeResource binding (DSTextPrimaryBrush);
        // DSDangerBrush is a flat, non-themed resource (see DesignSystem.xaml), so setting it
        // directly from code doesn't need theme resolution.
        LabelText.ClearValue(TextBlock.ForegroundProperty);
        if (isError) LabelText.Foreground = (Brush)Application.Current.Resources["DSDangerBrush"];

        var level = Math.Clamp(_controller.Level, 0f, 1f);
        var size = 8 + level * 12;
        LevelIndicator.Width = size;
        LevelIndicator.Height = size;
        LevelIndicator.Opacity = state == DictationController.DictationState.Listening
            ? 0.6 + level * 0.4
            : 0.5;
    }

    /// <summary>Mirrors HUDView.label's exact state-to-text mapping.</summary>
    private string LabelFor(DictationController.DictationState state) => state switch
    {
        DictationController.DictationState.Starting => "Listening…",
        DictationController.DictationState.Listening =>
            string.IsNullOrEmpty(_controller.Transcript) ? "Listening…" : _controller.Transcript,
        // Whisper (batch) transcribes in one pass on release, so there's nothing to show until
        // it lands - say what's happening instead of leaving an empty pill, same reasoning as
        // the Swift comment this mirrors.
        DictationController.DictationState.Finishing =>
            string.IsNullOrEmpty(_controller.Transcript) ? "Transcribing…" : _controller.Transcript,
        DictationController.DictationState.Error => _controller.ErrorMessage ?? "Something went wrong.",
        _ => "",
    };

    private void CloseButton_Click(object sender, RoutedEventArgs e) => _controller.CancelCurrentRecording();

    private void HudWindow_Closed(object sender, WindowEventArgs args)
    {
        StopPolling();
        _controller.StateChanged -= Controller_StateChanged;
        Settings.Changed -= Settings_Changed;
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW", SetLastError = true)]
    private static extern nint GetWindowLongPtr(nint hWnd, int nIndex);

    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW", SetLastError = true)]
    private static extern nint SetWindowLongPtr(nint hWnd, int nIndex, nint dwNewLong);

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint hWnd);
}
