using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Forms;
using Shush.Core.Support;

namespace Shush.Core.Core;

/// <summary>
/// Puts text into whatever field currently has keyboard focus. Mirrors
/// <c>TextInjector.swift</c>'s two-strategy approach and its central caveat: many apps report
/// a write as supported and then silently drop it, so a write's return value is never trusted
/// — only an *observed* change in the field counts as success.
/// </summary>
public static class TextInjector
{
    public static void Insert(string text)
    {
        if (string.IsNullOrEmpty(text)) return;

        if (TryInsertViaAutomation(text))
        {
            Log.Inject.Info($"Inserted {text.Length} chars via UI Automation");
            return;
        }

        Log.Inject.Info($"UI Automation insert unavailable/unverified - falling back to clipboard+Ctrl+V for {text.Length} chars");
        InsertViaClipboard(text);
    }

    // MARK: - Strategy 1: UI Automation, verified

    private static bool TryInsertViaAutomation(string text)
    {
        AutomationElement? focused;
        try
        {
            focused = AutomationElement.FocusedElement;
        }
        catch
        {
            return false;
        }

        if (focused is null) return false;

        if (!focused.TryGetCurrentPattern(ValuePattern.Pattern, out var patternObj) ||
            patternObj is not ValuePattern valuePattern)
        {
            return false;
        }

        string? before = TryReadValue(valuePattern);
        if (before is null) return false;

        try
        {
            // ValuePattern.SetValue replaces the whole field's content, unlike the Mac's
            // kAXSelectedTextAttribute (which inserts at the caret) — good enough for a
            // dictation target that's typically empty or being appended to via selection, but
            // a real caret-aware insert needs TextPattern/TextPattern2 where the target
          // supports it. Left as a known gap versus the Mac version; see the plan's Phase 1
            // notes.
            valuePattern.SetValue(before + text);
        }
        catch
        {
            return false;
        }

        var after = TryReadValue(valuePattern);
        // Same "movement, not exact match" rule as the Mac version — a silently-dropped write
        // looks identical to `before`.
        return after is not null && after != before;
    }

    private static string? TryReadValue(ValuePattern pattern)
    {
        try
        {
            return pattern.Current.Value;
        }
        catch
        {
            return null;
        }
    }

    // MARK: - Strategy 2: Clipboard + Ctrl+V

    private static void InsertViaClipboard(string text)
    {
        string? saved = null;
        try
        {
            if (Clipboard.ContainsText())
            {
                saved = Clipboard.GetText();
            }
        }
        catch { /* clipboard can be locked by another process; proceed without a restore */ }

        Clipboard.SetText(text);

        // Give the target app a moment to observe the new clipboard sequence number before
        // Ctrl+V arrives, or a fast paste can grab the previous contents.
        Thread.Sleep(40);
        PostCtrlV();

        // The paste is asynchronous in the target app; restore only once it's had time to
        // read the clipboard.
        Thread.Sleep(500);
        if (saved is not null)
        {
            try { Clipboard.SetText(saved); } catch { /* best effort */ }
        }
    }

    private const byte VK_CONTROL = 0x11;
    private const byte VK_V = 0x56;
    private const uint KEYEVENTF_KEYUP = 0x0002;

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, nint dwExtraInfo);

    private static void PostCtrlV()
    {
        keybd_event(VK_CONTROL, 0, 0, 0);
        keybd_event(VK_V, 0, 0, 0);
        keybd_event(VK_V, 0, KEYEVENTF_KEYUP, 0);
        keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, 0);
    }
}
