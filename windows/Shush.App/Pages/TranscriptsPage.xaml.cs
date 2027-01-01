using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.App.Dialogs;
using Shush.Core.Core;
using Shush.Core.Support;
using Windows.ApplicationModel.DataTransfer;

namespace Shush.App.Pages;

/// <summary>
/// Port of TranscriptionsPage in MainWindow.swift: search, record, copy, fix a word, check
/// grammar, delete. Transcripts synced from other devices are read only.
/// </summary>
public sealed partial class TranscriptsPage : Page
{
    private readonly ListLayout _list;
    private readonly Button _record;

    public TranscriptsPage()
    {
        InitializeComponent();
        _list = new ListLayout(Host, "Transcripts", "Search transcripts", Refresh);
        _record = Ui.Primary("Record", () =>
        {
            if (DictationController.IsActive(App.Dictation.State)) App.Dictation.StopButtonRecording();
            else App.Dictation.StartButtonRecording();
        });
        _list.Actions.Children.Add(_record);
        Loaded += (_, _) =>
        {
            App.Dictation.StateChanged += Dictation_StateChanged;
            UpdateRecord();
            Refresh();
        };
        Unloaded += (_, _) => App.Dictation.StateChanged -= Dictation_StateChanged;
    }

    private void Dictation_StateChanged() => DispatcherQueue.TryEnqueue(() =>
    {
        UpdateRecord();
        // The run is saved before the state returns to Idle.
        if (App.Dictation.State == DictationController.DictationState.Idle) Refresh();
    });

    private void UpdateRecord() =>
        _record.Content = L.T(DictationController.IsActive(App.Dictation.State) ? "Stop" : "Record");

    private void Refresh()
    {
        var query = _list.Search.Text.Trim();
        var mine = RunLog.Load();
        var ids = mine.Select(r => r.RunId).ToHashSet();
        var others = RunLog.OtherDevices()
            .Where(r => !ids.Contains(r.Id))
            .Select(r => (r.Id, r.Date, r.Engine, r.Text, Mine: false));
        var all = mine.Select(r => (Id: r.RunId, r.Date, r.Engine, r.Text, Mine: true))
            .Concat(others)
            .OrderByDescending(r => r.Date)
            .ToList();
        var shown = all.Where(r => query.Length == 0 || r.Text.Contains(query, StringComparison.CurrentCultureIgnoreCase));
        _list.Show(shown.Take(300).Select(r => Row(r.Id, r.Date, r.Engine, r.Text, r.Mine)),
            all.Count == 0 ? "No transcripts yet" : "No matches",
            all.Count == 0 ? "Hit Record to start dictating." : "Try a different search.");
    }

    private UIElement Row(Guid id, DateTime date, string engine, string words, bool mine)
    {
        var body = Ui.Own(words);
        body.IsTextSelectionEnabled = true;
        // Arabic reads from the right, whatever the interface language.
        var arabic = words.FirstOrDefault(char.IsLetter) is >= '\u0600' and <= '\u06FF';
        body.FlowDirection = arabic ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

        var meta = Ui.Own($"{engine} · {date.ToLocalTime():g}{(mine ? "" : " · " + L.T("another device"))}", "DSHintStyle");
        meta.VerticalAlignment = VerticalAlignment.Center;

        var copy = Ui.Link("Copy", () => { });
        copy.Click += (_, _) =>
        {
            var package = new DataPackage();
            package.SetText(words);
            Clipboard.SetContent(package);
            copy.Content = L.T("Copied");
        };
        var actions = Ui.Line(copy,
            Ui.Link("Fix a word", () => _ = FixAsync(id, words, mine)),
            Ui.Link("Check grammar", () => _ = GrammarAsync(id, words, mine)));
        if (mine)
        {
            actions.Children.Add(Ui.Link("Delete", () =>
            {
                RunLog.Delete(id);
                Refresh();
            }));
        }
        return Ui.Card(Ui.Column(8, body, meta, actions));
    }

    private async Task FixAsync(Guid id, string words, bool mine)
    {
        await FixWordDialog.ShowAsync(XamlRoot, words, mine ? id : null);
        Refresh();
    }

    private async Task GrammarAsync(Guid id, string words, bool mine)
    {
        await GrammarDialog.ShowAsync(XamlRoot, words, mine ? id : null);
        Refresh();
    }
}
