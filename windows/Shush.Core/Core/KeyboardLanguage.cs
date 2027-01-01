using System.Runtime.InteropServices;

namespace Shush.Core.Core;

/// <summary>
/// Ties the dictation language to the keyboard language of the window being typed into, so
/// Windows' own shortcut switches Shush too. Mirrors <c>KeyboardLanguage.swift</c>.
/// </summary>
public static class KeyboardLanguage
{
    private const uint WM_INPUTLANGCHANGEREQUEST = 0x0050;

    /// <returns>Whether the keyboard asks for Arabic, or null with no Arabic keyboard to follow.</returns>
    public static bool? CurrentIsArabic()
    {
        if (!Layouts().Any(IsArabic)) return null;
        return IsArabic(LayoutOf(FocusedWindow()));
    }

    /// <summary>What was read and from which app, for the log.</summary>
    public static string Describe()
    {
        var window = FocusedWindow();
        GetWindowThreadProcessId(window, out var processId);
        string app;
        try { app = System.Diagnostics.Process.GetProcessById((int)processId).ProcessName; }
        catch (Exception) { app = "unknown"; }
        var installed = string.Join(",", Layouts().Select(l => $"{l & 0xFFFF:X4}"));
        return $"app={app} layout={LayoutOf(window) & 0xFFFF:X4} installed={installed}";
    }

    /// <summary>
    /// The window that gets the typing. Each thread has its own keyboard language, and in apps
    /// such as Windows 11's Notepad the focused control runs on another thread than the window
    /// around it, which keeps the old language.
    /// </summary>
    private static nint FocusedWindow()
    {
        var info = new GuiThreadInfo { Size = Marshal.SizeOf<GuiThreadInfo>() };
        return GetGUIThreadInfo(0, ref info) && info.Focus != 0 ? info.Focus : GetForegroundWindow();
    }

    private static nint LayoutOf(nint window) => GetKeyboardLayout(GetWindowThreadProcessId(window, out _));

    /// <summary>Moves the keyboard along when the language is switched inside Shush.</summary>
    public static void Select(bool arabic)
    {
        var current = CurrentIsArabic();
        if (current is null || current == arabic) return;
        var layout = Layouts().FirstOrDefault(l => IsArabic(l) == arabic);
        if (layout != 0) PostMessage(FocusedWindow(), WM_INPUTLANGCHANGEREQUEST, 0, layout);
    }

    private static bool IsArabic(nint layout) => (layout & 0x3FF) == 0x01;

    private static nint[] Layouts()
    {
        var layouts = new nint[32];
        var count = GetKeyboardLayoutList(layouts.Length, layouts);
        return layouts[..Math.Max(count, 0)];
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct GuiThreadInfo
    {
        public int Size;
        public int Flags;
        public nint Active, Focus, Capture, MenuOwner, MoveSize, Caret;
        public int CaretLeft, CaretTop, CaretRight, CaretBottom;
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint hWnd, out uint processId);
    [DllImport("user32.dll")] private static extern bool GetGUIThreadInfo(uint thread, ref GuiThreadInfo info);
    [DllImport("user32.dll")] private static extern nint GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] private static extern int GetKeyboardLayoutList(int size, [Out] nint[] layouts);
    [DllImport("user32.dll", EntryPoint = "PostMessageW")] private static extern bool PostMessage(nint hWnd, uint msg, nint wParam, nint lParam);
}
