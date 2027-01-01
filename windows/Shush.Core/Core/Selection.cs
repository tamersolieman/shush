using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace Shush.Core.Core;

/// <summary>
/// The text selected in the app in front, read by pressing Ctrl+C and putting the clipboard back.
/// Mirrors <c>SelectionReplacer.swift</c>. Call on the UI thread: the clipboard needs it.
/// </summary>
public static class Selection
{
    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, nint dwExtraInfo);

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    [DllImport("user32.dll")]
    private static extern nint GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(nint window);

    public static nint Foreground => GetForegroundWindow();

    public static async Task<string?> CopyAsync()
    {
        // The shortcut's keys are usually still down; wait so they don't mix into Ctrl+C.
        for (var i = 0; i < 100 && ModifierHeld(); i++) await Task.Delay(20);

        var saved = Save();
        var before = GetClipboardSequenceNumber();
        keybd_event(0x11, 0, 0, 0);
        keybd_event((byte)'C', 0, 0, 0);
        keybd_event((byte)'C', 0, 2, 0);
        keybd_event(0x11, 0, 2, 0);

        for (var i = 0; i < 40 && GetClipboardSequenceNumber() == before; i++) await Task.Delay(20);
        // Nothing was copied, so the clipboard is still the user's.
        if (GetClipboardSequenceNumber() == before) return null;

        string? copied = null;
        try
        {
            if (Clipboard.ContainsText()) copied = Clipboard.GetText();
        }
        catch (ExternalException)
        {
        }
        Restore(saved);
        return copied;
    }

    /// <summary>
    /// Replaces the selection in <paramref name="window"/>, only after confirming it is still
    /// the one that was previewed.
    /// </summary>
    public static async Task<bool> ReplaceAsync(nint window, string original, string text)
    {
        SetForegroundWindow(window);
        await Task.Delay(150);
        if (GetForegroundWindow() != window) return false;
        var selected = await CopyAsync();
        if (selected is null || Normalized(selected) != Normalized(original)) return false;
        await TextInjector.InsertAsync(text);
        return true;
    }

    private static string Normalized(string text) =>
        text.Replace("\r\n", "\n").Replace('\r', '\n').Replace('\u00a0', ' ').Trim();

    private static bool ModifierHeld() =>
        new[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }.Any(k => (GetAsyncKeyState(k) & 0x8000) != 0);

    /// <summary>Puts back what <see cref="Save"/> kept.</summary>
    internal static void Restore(DataObject? saved)
    {
        try
        {
            if (saved is null) Clipboard.Clear();
            else Clipboard.SetDataObject(saved, true, 10, 40);
        }
        catch (ExternalException)
        {
        }
    }

    /// <summary>A copy of what is on the clipboard: text, files or a picture.</summary>
    internal static DataObject? Save()
    {
        try
        {
            var current = Clipboard.GetDataObject();
            if (current is null) return null;
            var copy = new DataObject();
            var any = false;
            foreach (var format in new[] { DataFormats.UnicodeText, DataFormats.Rtf, DataFormats.Html, DataFormats.FileDrop, DataFormats.Bitmap })
            {
                if (current.GetDataPresent(format) && current.GetData(format) is { } data)
                {
                    copy.SetData(format, data);
                    any = true;
                }
            }
            return any ? copy : null;
        }
        catch (ExternalException)
        {
            return null;
        }
    }
}
