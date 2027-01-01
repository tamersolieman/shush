using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Support;
using Shush.Dictionary;
using Windows.Storage.Pickers;

namespace Shush.App.Pages;

/// <summary>Port of SnippetsPanel.swift: say a short cue, Shush types the full text.</summary>
public sealed partial class SnippetsPage : Page
{
    private readonly ListLayout _list;

    public SnippetsPage()
    {
        InitializeComponent();
        _list = new ListLayout(Host, "Snippets", "Search snippets", Refresh);
        _list.Actions.Children.Add(Ui.Button("Import", () => _ = ImportAsync()));
        _list.Actions.Children.Add(Ui.Button("Export", () => _ = ExportAsync()));
        _list.Actions.Children.Add(Ui.Primary("+ Add snippet", () => _ = EditAsync(null)));
        Loaded += (_, _) =>
        {
            SnippetStore.Shared.Changed += Store_Changed;
            Refresh();
        };
        Unloaded += (_, _) => SnippetStore.Shared.Changed -= Store_Changed;
    }

    private void Store_Changed() => DispatcherQueue.TryEnqueue(Refresh);

    private void Refresh()
    {
        var query = _list.Search.Text.Trim();
        var all = SnippetStore.Shared.Items;
        var shown = all.Where(s => query.Length == 0
            || s.Cue.Contains(query, StringComparison.CurrentCultureIgnoreCase)
            || s.Text.Contains(query, StringComparison.CurrentCultureIgnoreCase));
        _list.Show(shown.Select(Row),
            all.Count == 0 ? "No snippets yet" : "No matches",
            all.Count == 0 ? "Say a short cue and Shush types the full text." : "Try a different search.");
    }

    private UIElement Row(Snippet snippet)
    {
        var body = Ui.Own(snippet.Text, "DSHintStyle");
        body.MaxLines = 3;
        var text = Ui.Column(4, Ui.Own(snippet.Cue), body);
        text.Opacity = snippet.IsEnabled ? 1 : 0.5;
        return ListLayout.Row(text,
            Ui.Link("Edit", () => _ = EditAsync(snippet)),
            Ui.Link("Delete", () => SnippetStore.Shared.Replace(SnippetStore.Shared.Items.Where(s => s.Id != snippet.Id))),
            Ui.Toggle(snippet.IsEnabled, on => SnippetStore.Shared.Replace(
                SnippetStore.Shared.Items.Select(s => s.Id == snippet.Id ? s with { IsEnabled = on } : s))));
    }

    private async Task EditAsync(Snippet? snippet)
    {
        var cue = Ui.Field(snippet?.Cue ?? "", "my calendly");
        var text = Ui.Field(snippet?.Text ?? "", "The full text to type", multiline: true);
        text.MinHeight = 140;

        var formats = Ui.Line();
        foreach (var (title, style) in new[]
        {
            ("Bold", SnippetFormat.Style.Bold), ("Italic", SnippetFormat.Style.Italic),
            ("• List", SnippetFormat.Style.BulletList), ("1. List", SnippetFormat.Style.NumberedList),
            ("Link", SnippetFormat.Style.Link),
        })
        {
            formats.Children.Add(Ui.Link(title, () =>
            {
                var edit = SnippetFormat.Apply(style, text.Text, text.SelectionStart, text.SelectionStart + text.SelectionLength);
                text.Text = edit.Text;
                text.Focus(FocusState.Programmatic);
                text.Select(edit.Start, edit.End - edit.Start);
            }));
        }

        var content = Ui.Column(6,
            Ui.Text("When you say", "DSHeaderStyle"), cue,
            Ui.Text("Type", "DSHeaderStyle"), formats, text);
        content.MinWidth = 420;

        var dialog = Ui.Dialog(XamlRoot, snippet is null ? "New snippet" : "Edit snippet", content, "Save", "Cancel");
        void Check() => dialog.IsPrimaryButtonEnabled = Snippet.Key(cue.Text).Length > 0 && text.Text.Length > 0;
        cue.TextChanged += (_, _) => Check();
        text.TextChanged += (_, _) => Check();
        Check();
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;

        var saved = new Snippet
        {
            Cue = cue.Text.Trim(),
            // The box breaks lines with a carriage return alone.
            Text = text.Text.Replace("\r\n", "\n").Replace('\r', '\n'),
            IsEnabled = snippet?.IsEnabled ?? true,
        };
        var items = SnippetStore.Shared.Items.ToList();
        var index = snippet is null ? -1 : items.FindIndex(s => s.Id == snippet.Id);
        if (index < 0) items.Add(saved);
        else items[index] = saved with { Id = snippet!.Id };
        _list.Search.Text = "";
        SnippetStore.Shared.Replace(items);
    }

    private static void Own(object picker)
    {
        WinRT.Interop.InitializeWithWindow.Initialize(picker, App.MainWindowHandle);
    }

    private async Task ImportAsync()
    {
        var picker = new FileOpenPicker();
        Own(picker);
        picker.FileTypeFilter.Add(".json");
        if (await picker.PickSingleFileAsync() is not { } file) return;
        try
        {
            var imported = SnippetFile.Decode(await System.IO.File.ReadAllTextAsync(file.Path));
            SnippetStore.Shared.Replace(SnippetFile.Merge(imported, SnippetStore.Shared.Items));
            _list.Footer.Text = L.IsArabic ? $"تم استيراد {imported.Count}" : $"Imported {imported.Count}";
        }
        catch (Exception ex) when (ex is JsonException or System.IO.IOException or UnauthorizedAccessException)
        {
            _list.Footer.Text = L.T("Couldn't import. Expected a JSON array of {\"cue\", \"text\"}.");
        }
    }

    private async Task ExportAsync()
    {
        var picker = new FileSavePicker { SuggestedFileName = "snippets" };
        Own(picker);
        picker.FileTypeChoices.Add("JSON", new List<string> { ".json" });
        if (await picker.PickSaveFileAsync() is not { } file) return;
        await System.IO.File.WriteAllTextAsync(file.Path, SnippetFile.Encode(SnippetStore.Shared.Items));
        _list.Footer.Text = L.T("Exported.");
    }
}
