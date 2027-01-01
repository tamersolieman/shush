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
        var thread = GetWindowThreadProcessId(GetForegroundWindow(), 0);
        return IsArabic(GetKeyboardLayout(thread));
    }

    /// <summary>Moves the keyboard along when the language is switched inside Shush.</summary>
    public static void Select(bool arabic)
    {
        var current = CurrentIsArabic();
        if (current is null || current == arabic) return;
        var layout = Layouts().FirstOrDefault(l => IsArabic(l) == arabic);
        if (layout != 0) PostMessage(GetForegroundWindow(), WM_INPUTLANGCHANGEREQUEST, 0, layout);
    }

    private static bool IsArabic(nint layout) => (layout & 0x3FF) == 0x01;

    private static nint[] Layouts()
    {
        var layouts = new nint[32];
        var count = GetKeyboardLayoutList(layouts.Length, layouts);
        return layouts[..Math.Max(count, 0)];
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint hWnd, nint processId);
    [DllImport("user32.dll")] private static extern nint GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] private static extern int GetKeyboardLayoutList(int size, [Out] nint[] layouts);
    [DllImport("user32.dll", EntryPoint = "PostMessageW")] private static extern bool PostMessage(nint hWnd, uint msg, nint wParam, nint lParam);
}
