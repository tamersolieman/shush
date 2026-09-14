using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.ApplicationModel.DataTransfer;
using Shush.Core.Support;

namespace Shush.App.Pages;

/// <summary>
/// Port of TranscriptionsPage/TranscriptCard in MainWindow.swift over the already-built
/// <see cref="RunLog"/>: search, list, copy, delete.
///
/// Unlike <see cref="Shush.Dictionary.DictionaryStore"/>, RunLog has no Changed event or
/// FileSystemWatcher - it's a plain read/write-on-demand static API. So this page reloads via
/// <see cref="RunLog.Load"/> itself on <c>Loaded</c>, and again after any delete it performs,
/// rather than subscribing to a live-change notification.
/// </summary>
public sealed partial class TranscriptsPage : Page
{
    public TranscriptsPage()
    {
        InitializeComponent();
    }

    private void Page_Loaded(object sender, RoutedEventArgs e) => RefreshList();

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e) => RefreshList();

    private void RefreshList()
    {
        var query = (SearchBox.Text ?? "").Trim();
        var allRuns = RunLog.Load();

        // Most-recent-first, mirroring the Swift side's `Array(store.runs.reversed())`.
        var mostRecentFirst = ((IEnumerable<DictationRun>)allRuns).Reverse();

        var filtered = query.Length == 0
            ? mostRecentFirst.ToList()
            : mostRecentFirst.Where(r => r.Text.Contains(query, StringComparison.OrdinalIgnoreCase)).ToList();

        RunsListView.ItemsSource = filtered.Select(ToRow).ToList();

        var isEmpty = filtered.Count == 0;
        EmptyStatePanel.Visibility = isEmpty ? Visibility.Visible : Visibility.Collapsed;
        RunsScrollViewer.Visibility = isEmpty ? Visibility.Collapsed : Visibility.Visible;

        if (isEmpty)
        {
            var noRunsAtAll = allRuns.Count == 0;
            EmptyTitleText.Text = noRunsAtAll ? "No transcripts yet" : "No matches";
            EmptyDetailText.Text = noRunsAtAll ? "Hit Record to start dictating." : "Try a different search.";
        }
    }

    private static TranscriptRunRow ToRow(DictationRun run) => new()
    {
        RunId = run.RunId,
        Text = run.Text,
        MetaText = $"{run.Engine} · {run.Date.ToLocalTime():t}",
    };

    private void CopyButton_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).Tag is not TranscriptRunRow row) return;
        if (((Button)sender).Content is not TextBlock label) return;

        var package = new DataPackage();
        package.SetText(row.Text);
        Clipboard.SetContent(package);

        label.Text = "Copied";
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1200) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            label.Text = "Copy";
        };
        timer.Start();
    }

    private void DeleteButton_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).Tag is not TranscriptRunRow row) return;
        RunLog.Delete(row.RunId);
        RefreshList();
    }
}

/// <summary>
/// Display-only projection of a <see cref="DictationRun"/> for <c>RunRowTemplate</c> in
/// TranscriptsPage.xaml - precomputes the "{engine} &#183; {time}" meta string so the template
/// can bind with plain <c>x:Bind</c>, same pattern as DictionaryEntryRow in DictionaryPage.
/// </summary>
internal sealed class TranscriptRunRow
{
    public required Guid RunId { get; init; }
    public required string Text { get; init; }
    public required string MetaText { get; init; }
}
