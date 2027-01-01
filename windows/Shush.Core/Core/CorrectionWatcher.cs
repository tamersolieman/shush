using System.Windows.Automation;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.Core.Core;

/// <summary>
/// Watches the one field Shush just typed into, for a short while. If the user corrects a word
/// there by hand, offers it as a dictionary rule. Mirrors <c>CorrectionWatcher.swift</c>; it
/// reads the field every second rather than being told, which every app supports alike.
/// </summary>
public static class CorrectionWatcher
{
    private static CancellationTokenSource? _current;

    /// <param name="found">Called from a background thread, at most once.</param>
    public static void Observe(string injected, Action<CorrectionDiff.Correction> found)
    {
        Cancel();
        var cancel = _current = new CancellationTokenSource(TimeSpan.FromSeconds(25));
        _ = Task.Run(() => WatchAsync(injected, found, cancel.Token));
    }

    public static void Cancel() => _current?.Cancel();

    private static async Task WatchAsync(string injected, Action<CorrectionDiff.Correction> found, CancellationToken cancel)
    {
        try
        {
            await Task.Delay(700, cancel); // the paste lands
            var field = AutomationElement.FocusedElement;
            if (field is null || field.Current.IsPassword) return;
            var original = Read(field);
            if (original is null || !original.Replace("\r\n", "\n").Contains(injected.Replace("\r\n", "\n"))) return;

            var last = original;
            while (true)
            {
                await Task.Delay(1500, cancel);
                var now = Read(field);
                if (now is null) return;
                // Read again only once typing has stopped, so half a word is not offered.
                if (now == last && now != original && CorrectionDiff.Detect(original, now) is { } correction)
                {
                    found(correction);
                    return;
                }
                last = now;
            }
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            Log.Correction.Info($"Cannot watch this field: {ex.Message}");
        }
    }

    private static string? Read(AutomationElement field)
    {
        if (field.TryGetCurrentPattern(ValuePattern.Pattern, out var value)) return ((ValuePattern)value).Current.Value;
        if (field.TryGetCurrentPattern(TextPattern.Pattern, out var text))
        {
            return ((TextPattern)text).DocumentRange.GetText(20_000);
        }
        return null;
    }
}
