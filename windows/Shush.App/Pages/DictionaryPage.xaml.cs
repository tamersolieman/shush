using System.Diagnostics;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.App.Dialogs;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.App.Pages;

/// <summary>
/// Port of DictionaryPanel.swift: one row per word, with every way it is misheard.
/// <see cref="DictionaryStore.Changed"/> can come from a file watcher's thread.
/// </summary>
public sealed partial class DictionaryPage : Page
{
    private readonly ListLayout _list;

    public DictionaryPage()
    {
        InitializeComponent();
        _list = new ListLayout(Host, "Dictionary", "Search words, mishearings or notes", Refresh);
        _list.Actions.Children.Add(Ui.Primary("+ Add word", () => _ = WordDialog.ShowAsync(XamlRoot, null)));
        _list.Actions.Children.Add(Ui.Link("Show file", () => Process.Start(
            new ProcessStartInfo("explorer.exe", $"/select,\"{DictionaryStore.FilePath}\"") { UseShellExecute = true })));
        Loaded += (_, _) =>
        {
            DictionaryStore.Shared.Changed += Store_Changed;
            Refresh();
        };
        Unloaded += (_, _) => DictionaryStore.Shared.Changed -= Store_Changed;
    }

    private void Store_Changed() => DispatcherQueue.TryEnqueue(Refresh);

    private void Refresh()
    {
        var all = DictionaryWord.Group(DictionaryStore.Shared.Entries);
        var matching = DictionaryStore.Shared.Filtered(_list.Search.Text).Select(e => e.Write).ToHashSet();
        var words = all.Where(w => matching.Contains(w.Write)).ToList();
        _list.Show(words.Select(Row),
            all.Count == 0 ? "Dictionary is empty" : "No matches",
            all.Count == 0 ? "Add words it keeps getting wrong." : "Try a different search.");
        _list.Footer.Text = L.IsArabic ? $"عدد الكلمات: {all.Count}" : $"{all.Count} {(all.Count == 1 ? "word" : "words")}";
    }

    private UIElement Row(DictionaryWord word)
    {
        var text = Ui.Column(4, Ui.Own(word.Write));
        if (word.Mishearings.Count > 0)
        {
            var heard = word.Mishearings.Select(m =>
                word.WhenItFits.Contains(m.ToLowerInvariant()) ? $"{m} ({L.T("when it fits")})" : m);
            text.Children.Add(Ui.Own($"{string.Join(L.IsArabic ? "، " : ", ", heard)}  {(L.IsArabic ? "←" : "→")}  {word.Write}", "DSHintStyle"));
        }
        if (word.Note.Length > 0) text.Children.Add(Ui.Own(word.Note, "DSHintStyle"));
        text.Opacity = word.IsEnabled ? 1 : 0.5;

        return ListLayout.Row(text,
            Ui.Link("Edit", () => _ = WordDialog.ShowAsync(XamlRoot, word)),
            Ui.Link("Delete", () => DictionaryStore.Shared.Delete(word.Write)),
            Ui.Toggle(word.IsEnabled, on => DictionaryStore.Shared.SetEnabled(word.Write, on)));
    }
}
