using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Forms;
using Shush.Core.Support;

namespace Shush.Core.Core;

/// <summary>
/// Puts text into whatever field has keyboard focus, by pasting it: the one way that types at
/// the cursor, replaces a selection and can be undone in every app. The clipboard is put back
/// afterwards. (Writing the field through UI Automation replaces its whole contents, so text
/// dictated in the middle of a document landed at its end.) Call on the UI thread.
/// </summary>
public static class TextInjector
{
    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, nint dwExtraInfo);

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    /// <summary>One paste at a time, or the second would save the first one's text as the clipboard.</summary>
    private static readonly SemaphoreSlim Pasting = new(1, 1);

    /// <summary>
    /// The waits are awaited, never slept: the keyboard hook lives on this thread, and the
    /// Ctrl+V sent here only reaches the app once this thread is free to answer the hook.
    /// </summary>
    public static async Task InsertAsync(string text)
    {
        if (string.IsNullOrEmpty(text)) return;
        await Pasting.WaitAsync();
        try
        {
            var saved = Selection.Save();
            if (!Put(text))
            {
                Log.Inject.Error("The clipboard is held by another app; nothing was typed");
                return;
            }
            var ours = GetClipboardSequenceNumber();
            Log.Inject.Info($"Pasting {text.Length} chars");

            // Give the target app a moment to see the new clipboard before Ctrl+V arrives, and
            // time to read it before it is put back.
            await Task.Delay(40);
            keybd_event(0x11, 0, 0, 0);
            keybd_event((byte)'V', 0, 0, 0);
            keybd_event((byte)'V', 0, 2, 0);
            keybd_event(0x11, 0, 2, 0);
            await Task.Delay(500);
            // Something copied meanwhile is newer than what was saved.
            if (GetClipboardSequenceNumber() == ours) Selection.Restore(saved);
        }
        finally
        {
            Pasting.Release();
        }
    }

    /// <summary>The dictated text is kept out of clipboard history.</summary>
    private static bool Put(string text)
    {
        var data = new DataObject();
        data.SetData(DataFormats.UnicodeText, text);
        data.SetData("ExcludeClipboardContentFromMonitorProcessing", new MemoryStream(new byte[4]));
        try
        {
            Clipboard.SetDataObject(data, true, 10, 40);
            return true;
        }
        catch (ExternalException)
        {
            return false;
        }
    }

    /// <summary>
    /// Swaps text that was just typed for another, only when it can be found and selected in
    /// the focused field. Nothing is ever overwritten by guesswork.
    /// </summary>
    public static async Task<bool> ReplaceAsync(string typed, string replacement)
    {
        try
        {
            var field = AutomationElement.FocusedElement;
            if (field is null || !field.TryGetCurrentPattern(TextPattern.Pattern, out var pattern)) return false;
            var found = ((TextPattern)pattern).DocumentRange.FindText(typed, backward: true, ignoreCase: false);
            if (found is null) return false;
            found.Select();
            var selected = ((TextPattern)pattern).GetSelection();
            if (selected.Length != 1 || selected[0].GetText(-1) != typed) return false;
        }
        catch (Exception ex)
        {
            Log.Inject.Info($"Cannot select the typed text: {ex.Message}");
            return false;
        }
        await InsertAsync(replacement);
        return true;
    }
}
