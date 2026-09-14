using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.ApplicationModel.DataTransfer;
using Shush.Core.Core;
using Shush.Core.Support;

namespace Shush.App.Pages;

/// <summary>
/// Port of TranscriptionsPage/TranscriptCard in MainWindow.swift over the already-built
/// <see cref="RunLog"/>: search, list, copy, delete — plus a port of the same Swift file's
/// <c>RecordControl</c> (record/stop button + elapsed mm:ss timer), wired to the shared
/// <see cref="App.Dictation"/> controller.
///
/// Unlike <see cref="Shush.Dictionary.DictionaryStore"/>, RunLog has no Changed event or
/// FileSystemWatcher - it's a plain read/write-on-demand static API. So this page reloads via
/// <see cref="RunLog.Load"/> itself on <c>Loaded</c>, after any delete it performs, and after
/// any dictation run completes (the controller going back to <c>Idle</c> is our proxy for "a
/// new run may have just been appended"), rather than subscribing to a live-change notification.
///
/// <see cref="DictationController.StateChanged"/> can fire from a background thread (it's
/// raised from the hotkey/audio-capture callbacks), so <see cref="Dictation_StateChanged"/>
/// marshals back onto the UI thread via <see cref="FrameworkElement.DispatcherQueue"/> before
/// touching any control — same consideration <c>DictionaryPage</c> handles for
/// <c>DictionaryStore.Changed</c>.
/// </summary>
public sealed partial class TranscriptsPage : Page
{
    private DispatcherTimer? _elapsedTimer;
    private DateTime? _recordingStartedAt;

    public TranscriptsPage()
    {
        InitializeComponent();
    }

    private void Page_Loaded(object sender, RoutedEventArgs e)
    {
        App.Dictation.StateChanged += Dictation_StateChanged;
        UpdateRecordUI();
        RefreshList();
    }

    private void Page_Unloaded(object sender, RoutedEventArgs e)
    {
        App.Dictation.StateChanged -= Dictation_StateChanged;
        StopElapsedTimer();
    }

    private void Dictation_StateChanged()
    {
        DispatcherQueue.TryEnqueue(() =>
        {
            UpdateRecordUI();
            // The run (if any) was appended to RunLog by the time State flips back to Idle -
            // EndDictation() calls RunLog.Record before setting the state, see
            // DictationController.cs.
            if (App.Dictation.State == DictationController.DictationState.Idle) RefreshList();
        });
    }

    private void RecordButton_Click(object sender, RoutedEventArgs e)
    {
        var controller = App.Dictation;
        if (IsActive(controller.State)) controller.StopButtonRecording();
        else controller.StartButtonRecording();
    }

    private void UpdateRecordUI()
    {
        var active = IsActive(App.Dictation.State);

        RecordButtonLabel.Text = active ? "Stop" : "Record";
        VisualStateManager.GoToState(RecordButton, active ? "Recording" : "Idle", true);
        ElapsedText.Visibility = active ? Visibility.Visible : Visibility.Collapsed;

        if (active)
        {
            _recordingStartedAt ??= DateTime.UtcNow;
            if (_elapsedTimer is null)
            {
                _elapsedTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
                _elapsedTimer.Tick += ElapsedTimer_Tick;
                _elapsedTimer.Start();
            }
            UpdateElapsedText();
        }
        else
        {
            StopElapsedTimer();
            ElapsedText.Text = "00:00";
        }
    }

    private void ElapsedTimer_Tick(object? sender, object e) => UpdateElapsedText();

    private void UpdateElapsedText()
    {
        if (_recordingStartedAt is null) return;
        var elapsed = DateTime.UtcNow - _recordingStartedAt.Value;
        ElapsedText.Text = $"{(int)elapsed.TotalMinutes:D2}:{elapsed.Seconds:D2}";
    }

    private void StopElapsedTimer()
    {
        if (_elapsedTimer is not null)
        {
            _elapsedTimer.Stop();
            _elapsedTimer.Tick -= ElapsedTimer_Tick;
            _elapsedTimer = null;
        }
        _recordingStartedAt = null;
    }

    private static bool IsActive(DictationController.DictationState state) =>
        state is DictationController.DictationState.Starting
            or DictationController.DictationState.Listening
            or DictationController.DictationState.Finishing;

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
