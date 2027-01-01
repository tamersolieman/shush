using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Core;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.App;

/// <summary>
/// The two short notices after a dictation: "this word was changed because it fits" and "save
/// your correction to the dictionary?". One at a time; each leaves by itself.
/// </summary>
internal static class Notices
{
    private static Overlay? _current;
    private static DispatcherTimer? _timer;

    public static void Dismiss()
    {
        _timer?.Stop();
        _current?.Close();
        _current = null;
    }

    private static void Show(UIElement content, int height, int seconds)
    {
        Dismiss();
        var card = Ui.Card(content);
        card.CornerRadius = new CornerRadius(0);
        var overlay = _current = new Overlay(card);
        overlay.Show(380, height);
        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
        _timer.Tick += (_, _) => Dismiss();
        _timer.Start();
        // Reading takes longer than the timer allows for; hovering holds the notice.
        card.PointerEntered += (_, _) => _timer?.Stop();
        card.PointerExited += (_, _) => _timer?.Start();
    }

    private static TextBlock Arrow(string heard, string write)
    {
        var line = Ui.Own($"{heard}  {(L.IsArabic ? "←" : "→")}  {write}");
        line.TextTrimming = TextTrimming.CharacterEllipsis;
        line.TextWrapping = TextWrapping.NoWrap;
        return line;
    }

    public static void Fit(IReadOnlyList<FitChange> changes, string typed, string original)
    {
        var lines = Ui.Column(4);
        foreach (var change in changes.Take(3)) lines.Children.Add(Arrow(change.Heard, change.Write));
        var reason = Ui.Hint("Changed because it fits the sentence.");
        var keep = Ui.Link("Keep original", () => { });
        keep.Click += async (_, _) =>
        {
            CorrectionWatcher.Cancel();
            var run = RunLog.Load().LastOrDefault(r => r.Text == typed);
            if (run is not null) RunLog.Update(run.RunId, original);
            if (await TextInjector.ReplaceAsync(typed, original))
            {
                Dismiss();
                return;
            }
            var data = new Windows.ApplicationModel.DataTransfer.DataPackage();
            data.SetText(original);
            Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(data);
            reason.Text = L.T("Original copied. Paste it over the text.");
            keep.Visibility = Visibility.Collapsed;
        };
        Show(Ui.Column(8, lines, reason, Ui.Line(keep, Ui.Primary("OK", Dismiss))), 150 + 24 * Math.Min(changes.Count, 3), 8);
    }

    public static void Correction(CorrectionDiff.Correction correction)
    {
        var warning = DictionaryWarning.Check(DictionaryEntry.Correction(correction.Hear, correction.Write)).FirstOrDefault();
        var content = Ui.Column(8,
            Arrow(correction.Hear, correction.Write),
            Ui.Hint("Save this as a dictionary correction?"));
        if (warning is not null) content.Children.Add(Ui.Own(warning.Message, "DSDangerStyle"));
        content.Children.Add(Ui.Line(
            Ui.Link("Dismiss", Dismiss),
            Ui.Primary(warning is null ? "Save" : "Save anyway", () =>
            {
                DictionaryStore.Shared.Save(new DictionaryWord(correction.Write)
                {
                    Mishearings = [correction.Hear],
                }, null);
                Dismiss();
            })));
        Show(content, warning is null ? 150 : 210, 10);
    }
}
