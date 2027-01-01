using System.Diagnostics;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.App.Pages;

/// <summary>
/// Port of DictionaryPanel.swift over the already-built <see cref="DictionaryStore"/>: search,
/// list, add/edit (via <see cref="DictionaryEntryDialog"/>), enable/disable, delete.
///
/// Subscribes to <see cref="DictionaryStore.Changed"/> so a hand-edit of dictionary.txt, or a
/// mutation made while this page wasn't the active nav item, shows up immediately — the store
/// fires that event from a <c>FileSystemWatcher</c> callback thread, so the handler marshals
/// back onto the UI thread via <see cref="FrameworkElement.DispatcherQueue"/> before touching
/// any control.
/// </summary>
public sealed partial class DictionaryPage : Page
{
    public DictionaryPage()
    {
        InitializeComponent();
    }

    private void Page_Loaded(object sender, RoutedEventArgs e)
    {
        DictionaryStore.Shared.Changed += Store_Changed;
        RefreshList();
    }

    private void Page_Unloaded(object sender, RoutedEventArgs e)
    {
        DictionaryStore.Shared.Changed -= Store_Changed;
    }

    private void Store_Changed()
    {
        DispatcherQueue.TryEnqueue(RefreshList);
    }

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e) => RefreshList();

    private void RefreshList()
    {
        var query = SearchBox.Text ?? "";
        var allEntries = DictionaryStore.Shared.Entries;
        var filtered = DictionaryStore.Shared.Filtered(query);

        EntriesListView.ItemsSource = filtered.Select(ToRow).ToList();

        var isEmpty = filtered.Count == 0;
        EmptyStatePanel.Visibility = isEmpty ? Visibility.Visible : Visibility.Collapsed;
        EntriesScrollViewer.Visibility = isEmpty ? Visibility.Collapsed : Visibility.Visible;

        if (isEmpty)
        {
            var dictionaryIsEmpty = allEntries.Count == 0;
            EmptyTitleText.Text = dictionaryIsEmpty ? "Dictionary is empty" : "No matches";
            EmptyDetailText.Text = dictionaryIsEmpty
                ? "Add words it keeps getting wrong."
                : "Try a different search.";
        }

        CountText.Text = $"{allEntries.Count} {(allEntries.Count == 1 ? "entry" : "entries")}";
    }

    private static DictionaryEntryRow ToRow(DictionaryEntry entry)
    {
        var isCorrection = entry.EntryKind == DictionaryEntry.Kind.Correction;
        return new DictionaryEntryRow
        {
            Id = entry.Id,
            WriteText = entry.Write,
            KindLabel = isCorrection ? "Fix" : "Term",
            IsCorrection = isCorrection,
            HearWriteText = isCorrection ? $"{entry.Hear} → {entry.Write}" : "",
            IsEnabled = entry.IsEnabled,
            Opacity = entry.IsEnabled ? 1.0 : 0.5,
        };
    }

    private async void AddButton_Click(object sender, RoutedEventArgs e) => await ShowEditorAsync(null);

    private async void EditButton_Click(object sender, RoutedEventArgs e)
    {
        if (TryFindEntry(sender, out var entry)) await ShowEditorAsync(entry);
    }

    private void DeleteButton_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).Tag is Guid id) DictionaryStore.Shared.Delete(id);
    }

    private void EntryToggle_Toggled(object sender, RoutedEventArgs e)
    {
        var toggle = (ToggleSwitch)sender;
        if (toggle.Tag is not Guid id) return;

        var entry = DictionaryStore.Shared.Entries.FirstOrDefault(x => x.Id == id);
        if (entry is null || entry.IsEnabled == toggle.IsOn) return;

        DictionaryStore.Shared.Update(entry with { IsEnabled = toggle.IsOn });
    }

    private static bool TryFindEntry(object sender, out DictionaryEntry entry)
    {
        entry = null!;
        if (((FrameworkElement)sender).Tag is not Guid id) return false;

        var found = DictionaryStore.Shared.Entries.FirstOrDefault(x => x.Id == id);
        if (found is null) return false;

        entry = found;
        return true;
    }

    private async Task ShowEditorAsync(DictionaryEntry? entry)
    {
        var dialog = new DictionaryEntryDialog(entry) { XamlRoot = XamlRoot };
        var result = await dialog.ShowAsync();
        if (result != ContentDialogResult.Primary || dialog.Result is null) return;

        if (entry is null) DictionaryStore.Shared.Add(dialog.Result);
        else DictionaryStore.Shared.Update(dialog.Result);
    }

    private void RevealButton_Click(object sender, RoutedEventArgs e)
    {
        Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{DictionaryStore.FilePath}\"")
        {
            UseShellExecute = true,
        });
    }
}

/// <summary>
/// Display-only projection of a <see cref="DictionaryEntry"/> for <c>EntryRowTemplate</c> in
/// DictionaryPage.xaml — precomputes the per-kind label/subtitle/opacity so the template can
/// bind with plain <c>x:Bind</c> instead of value converters.
/// </summary>
internal sealed class DictionaryEntryRow
{
    public required Guid Id { get; init; }
    public required string WriteText { get; init; }
    public required string KindLabel { get; init; }
    public required bool IsCorrection { get; init; }
    public required string HearWriteText { get; init; }
    public required bool IsEnabled { get; init; }
    public required double Opacity { get; init; }
}
