using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;
using Windows.UI;
using Shush.Core.Core;
using Shush.Core.Support;

namespace Shush.App.Pages;

/// <summary>
/// Port of StatsDashboard.swift (DashboardHTML.swift is a separate, unrelated static-export
/// feature and is out of scope). The computed-properties layer
/// (<see cref="Shush.Core.Support.DictationStats"/>) lives in Shush.Core so its date/ratio
/// math is unit tested independently of this page — see
/// Shush.Core.Tests/DictationStatsTests.cs. This file is purely the WinUI presentation over
/// that layer.
///
/// Live-updating like <see cref="TranscriptsPage"/>: subscribes to
/// <see cref="App.Dictation"/>'s <see cref="DictationController.StateChanged"/> and
/// re-renders whenever a run completes (state returns to <c>Idle</c>), since
/// <see cref="LifetimeStatsStore.Shared"/> has already folded that run in by then (see
/// <c>DictationController.EndDictation</c> / <c>RunLog.Record</c>).
/// </summary>
public sealed partial class DashboardPage : Page
{
    private const double StreakCell = 15;
    private const double StreakSpacing = 4;
    private const double StreakGutter = 38;
    private const double StreakMonthLabelHeight = 14;
    private const int StreakDefaultWeeks = 20;
    private const int StreakMinWeeks = 8;
    private const double MonthlyTrendMaxBarHeight = 100;

    /// <summary>Row 0 = Sunday, matching <see cref="DictationStats.Streak"/>'s column layout.</summary>
    private static readonly string[] WeekdaySundayFirst = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

    private DictationStats? _stats;
    private int _streakPage;
    private int _streakWeeksSpanned = StreakDefaultWeeks;

    public DashboardPage()
    {
        InitializeComponent();
    }

    private void Page_Loaded(object sender, RoutedEventArgs e)
    {
        App.Dictation.StateChanged += Dictation_StateChanged;
        _streakPage = 0;
        RefreshDashboard();
    }

    private void Page_Unloaded(object sender, RoutedEventArgs e)
    {
        App.Dictation.StateChanged -= Dictation_StateChanged;
    }

    private void Dictation_StateChanged()
    {
        DispatcherQueue.TryEnqueue(() =>
        {
            if (App.Dictation.State == DictationController.DictationState.Idle) RefreshDashboard();
        });
    }

    private void RefreshDashboard()
    {
        var stats = new DictationStats(LifetimeStatsStore.Shared.Current);
        _stats = stats;

        if (stats.TotalRuns == 0)
        {
            EmptyStatePanel.Visibility = Visibility.Visible;
            ContentScrollViewer.Visibility = Visibility.Collapsed;
            return;
        }

        EmptyStatePanel.Visibility = Visibility.Collapsed;
        ContentScrollViewer.Visibility = Visibility.Visible;

        RenderKpiStrip(stats);
        RenderMonthlyTrend(stats);
        RenderDesktopUsage(stats);
        RenderCorrectionAccuracy(stats);
        RenderDictionaryFixes(stats);
        RenderBusiestWeekday(stats);
        RenderStreak();
    }

    // ================= KPI strip =================

    private void RenderKpiStrip(DictationStats stats)
    {
        KpiWordsValueText.Text = stats.TotalWords.ToString("N0");

        var monthOverMonth = stats.MonthOverMonth();
        if (monthOverMonth is null)
        {
            KpiTrendUpText.Visibility = Visibility.Collapsed;
            KpiTrendDownText.Visibility = Visibility.Collapsed;
            KpiTrendNoneText.Visibility = Visibility.Visible;
        }
        else if (monthOverMonth.Value >= 0)
        {
            KpiTrendUpText.Text = $"↑ {Math.Abs((int)Math.Round(monthOverMonth.Value))}% this month";
            KpiTrendUpText.Visibility = Visibility.Visible;
            KpiTrendDownText.Visibility = Visibility.Collapsed;
            KpiTrendNoneText.Visibility = Visibility.Collapsed;
        }
        else
        {
            KpiTrendDownText.Text = $"↓ {Math.Abs((int)Math.Round(monthOverMonth.Value))}% this month";
            KpiTrendDownText.Visibility = Visibility.Visible;
            KpiTrendUpText.Visibility = Visibility.Collapsed;
            KpiTrendNoneText.Visibility = Visibility.Collapsed;
        }

        KpiWpmValueText.Text = stats.WordsPerMinute > 0 ? Math.Round(stats.WordsPerMinute).ToString("0") : "—";
        KpiWpmSubText.Text = $"avg {stats.AvgWordsPerSession} / session";

        KpiTimeValueText.Text = stats.TotalTimeFormatted;
        KpiTimeSubText.Text = $"{stats.TotalRuns:N0} sessions";

        var streak = stats.Streak(page: 0);
        KpiStreakValueText.Text = streak.Current.ToString();
        KpiStreakSubText.Text = $"best {streak.Longest} days";

        KpiAccuracyValueText.Text = $"{stats.CorrectionRatePercent:0.0}%";
        KpiAccuracySubText.Text = $"{stats.DictionaryFixes} fixes";
    }

    // ================= Monthly trend =================

    private void RenderMonthlyTrend(DictationStats stats)
    {
        var points = stats.MonthlyTrend();
        Border[] bars = [Month0Bar, Month1Bar, Month2Bar, Month3Bar, Month4Bar, Month5Bar];
        TextBlock[] counts = [Month0CountText, Month1CountText, Month2CountText, Month3CountText, Month4CountText, Month5CountText];
        TextBlock[] labels = [Month0LabelText, Month1LabelText, Month2LabelText, Month3LabelText, Month4LabelText, Month5LabelText];

        for (var i = 0; i < bars.Length; i++)
        {
            if (i >= points.Count) continue;
            var point = points[i];
            bars[i].Height = Math.Max(point.Fraction * MonthlyTrendMaxBarHeight, 4);
            bars[i].Opacity = point.Fraction >= 0.999 ? 1.0 : 0.35;
            counts[i].Text = point.Words.ToString("N0");
            labels[i].Text = point.Label;
        }
    }

    // ================= Desktop usage =================

    private void RenderDesktopUsage(DictationStats stats)
    {
        var usage = stats.AppUsage();
        UsageCountText.Text = $"{usage.Count} apps";

        if (usage.Count == 0)
        {
            UsageEmptyText.Visibility = Visibility.Visible;
            UsageRowsPanel.Visibility = Visibility.Collapsed;
            return;
        }

        UsageEmptyText.Visibility = Visibility.Collapsed;
        UsageRowsPanel.Visibility = Visibility.Visible;

        Grid[] rows = [UsageRow0, UsageRow1, UsageRow2, UsageRow3, UsageRow4, UsageRow5];
        TextBlock[] initials = [UsageRow0Initial, UsageRow1Initial, UsageRow2Initial, UsageRow3Initial, UsageRow4Initial, UsageRow5Initial];
        ColumnDefinition[] fillCols = [UsageRow0FillCol, UsageRow1FillCol, UsageRow2FillCol, UsageRow3FillCol, UsageRow4FillCol, UsageRow5FillCol];
        ColumnDefinition[] emptyCols = [UsageRow0EmptyCol, UsageRow1EmptyCol, UsageRow2EmptyCol, UsageRow3EmptyCol, UsageRow4EmptyCol, UsageRow5EmptyCol];
        TextBlock[] countTexts = [UsageRow0Count, UsageRow1Count, UsageRow2Count, UsageRow3Count, UsageRow4Count, UsageRow5Count];
        TextBlock[] nameTexts = [UsageRow0Name, UsageRow1Name, UsageRow2Name, UsageRow3Name, UsageRow4Name, UsageRow5Name];

        for (var i = 0; i < rows.Length; i++)
        {
            if (i >= usage.Count)
            {
                rows[i].Visibility = Visibility.Collapsed;
                continue;
            }

            rows[i].Visibility = Visibility.Visible;
            var app = usage[i];

            initials[i].Text = app.Name.Length > 0 ? app.Name[..1].ToUpperInvariant() : "?";

            // Same minimum-visible-fraction floor as the Swift DynamicBar, so a small share
            // still shows a sliver rather than disappearing entirely.
            var fraction = Math.Clamp(app.Fraction, 0.08, 1.0);
            fillCols[i].Width = new GridLength(fraction, GridUnitType.Star);
            emptyCols[i].Width = new GridLength(1 - fraction, GridUnitType.Star);

            countTexts[i].Text = $"{app.RunCount} · {(int)Math.Round(app.Fraction * 100)}%";
            nameTexts[i].Text = app.Name;
        }
    }

    // ================= Correction accuracy =================

    private void RenderCorrectionAccuracy(DictationStats stats)
    {
        var accuracyPercent = 100 - stats.CorrectionRatePercent;
        var fraction = Math.Clamp(accuracyPercent / 100, 0, 1);

        AccuracyPercentText.Text = $"{accuracyPercent:0.0}%";
        AccuracyDetailText.Text = $"{stats.WordsCorrected:N0} of {stats.TotalWords:N0} words auto-corrected";
        AccuracyArcPath.Data = BuildArcGeometry(fraction, diameter: 72, strokeThickness: 10);
    }

    private static PathGeometry? BuildArcGeometry(double fraction, double diameter, double strokeThickness)
    {
        fraction = Math.Clamp(fraction, 0.0, 1.0);
        if (fraction <= 0.0001) return null;

        var radius = (diameter - strokeThickness) / 2;
        var center = new Point(diameter / 2, diameter / 2);
        // A true 360-degree sweep degenerates (start == end); stop just short so a "100%"
        // ring still renders as a full circle.
        var angle = fraction >= 0.999 ? 359.999 : fraction * 360.0;

        var start = PointOnCircle(center, radius, -90);
        var end = PointOnCircle(center, radius, -90 + angle);

        var figure = new PathFigure { StartPoint = start, IsClosed = false };
        figure.Segments.Add(new ArcSegment
        {
            Point = end,
            Size = new Size(radius, radius),
            SweepDirection = SweepDirection.Clockwise,
            IsLargeArc = angle > 180,
        });

        var geometry = new PathGeometry();
        geometry.Figures.Add(figure);
        return geometry;
    }

    private static Point PointOnCircle(Point center, double radius, double angleDegrees)
    {
        var radians = angleDegrees * Math.PI / 180.0;
        return new Point(center.X + radius * Math.Cos(radians), center.Y + radius * Math.Sin(radians));
    }

    // ================= Dictionary fixes =================

    private void RenderDictionaryFixes(DictationStats stats)
    {
        DictionaryFixesValueText.Text = stats.DictionaryFixes.ToString("N0");
    }

    // ================= Busiest weekday =================

    private void RenderBusiestWeekday(DictationStats stats)
    {
        var weekdays = stats.BusiestWeekdays(); // Monday-first, always 7 entries.
        TextBlock[] labels = [Weekday0LabelText, Weekday1LabelText, Weekday2LabelText, Weekday3LabelText, Weekday4LabelText, Weekday5LabelText, Weekday6LabelText];
        ColumnDefinition[] fillCols = [Weekday0FillCol, Weekday1FillCol, Weekday2FillCol, Weekday3FillCol, Weekday4FillCol, Weekday5FillCol, Weekday6FillCol];
        ColumnDefinition[] emptyCols = [Weekday0EmptyCol, Weekday1EmptyCol, Weekday2EmptyCol, Weekday3EmptyCol, Weekday4EmptyCol, Weekday5EmptyCol, Weekday6EmptyCol];
        Border[] fills = [Weekday0Fill, Weekday1Fill, Weekday2Fill, Weekday3Fill, Weekday4Fill, Weekday5Fill, Weekday6Fill];

        for (var i = 0; i < labels.Length && i < weekdays.Count; i++)
        {
            var day = weekdays[i];
            labels[i].Text = day.Label;
            var fraction = Math.Clamp(day.Fraction, 0, 1);
            fillCols[i].Width = new GridLength(fraction, GridUnitType.Star);
            emptyCols[i].Width = new GridLength(1 - fraction, GridUnitType.Star);
            fills[i].Opacity = fraction >= 0.999 ? 1.0 : 0.35;
        }
    }

    // ================= Streak calendar =================

    private void RenderStreak()
    {
        if (_stats is null) return;

        var streak = _stats.Streak(_streakPage, _streakWeeksSpanned);
        StreakTitleText.Text = $"{streak.Current} day streak";
        StreakLongestText.Text = $"Longest streak | {streak.Longest} days";
        StreakOlderButton.IsEnabled = streak.CanGoOlder;
        StreakNewerButton.IsEnabled = _streakPage > 0;

        RenderStreakGrid(streak);
    }

    private void StreakGridContainer_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        var weeks = (int)((e.NewSize.Width - StreakGutter + StreakSpacing) / (StreakCell + StreakSpacing));
        var weeksSpanned = Math.Max(StreakMinWeeks, weeks);
        if (weeksSpanned == _streakWeeksSpanned) return;

        _streakWeeksSpanned = weeksSpanned;
        RenderStreak();
    }

    private void StreakOlderButton_Click(object sender, RoutedEventArgs e)
    {
        _streakPage += 1;
        RenderStreak();
    }

    private void StreakNewerButton_Click(object sender, RoutedEventArgs e)
    {
        if (_streakPage == 0) return;
        _streakPage -= 1;
        RenderStreak();
    }

    /// <summary>
    /// Builds the GitHub-style day-cell grid. The only part of this page built entirely in
    /// code rather than static XAML slots, since the number of weeks shown is
    /// width-dependent/unbounded (see <see cref="StreakGridContainer_SizeChanged"/>). Uses
    /// only the flat (non-themed) <c>DSRoseBrush</c> — safe to fetch via a bare resource
    /// indexer, see the file header comment — plus two themed brushes read off the hidden
    /// "probe" elements in DashboardPage.xaml rather than resolved by hand in C#.
    /// </summary>
    private void RenderStreakGrid(StreakInfo streak)
    {
        StreakCanvas.Children.Clear();

        var weeksSpanned = streak.Columns.Count;
        if (weeksSpanned == 0) return;

        var gridTop = StreakMonthLabelHeight + StreakSpacing;
        StreakCanvas.Width = StreakGutter + weeksSpanned * StreakCell + Math.Max(weeksSpanned - 1, 0) * StreakSpacing;
        StreakCanvas.Height = gridTop + 7 * StreakCell + 6 * StreakSpacing;

        var tertiaryBrush = ThemedTertiaryTextProbe.Foreground;
        var surfaceSecondaryBrush = ThemedSurfaceSecondaryProbe.Background;
        var roseBrush = (SolidColorBrush)Application.Current.Resources["DSRoseBrush"];
        var roseColor = roseBrush.Color;

        for (var row = 0; row < 7; row++)
        {
            var label = new TextBlock
            {
                Text = WeekdaySundayFirst[row],
                FontSize = 9,
                Foreground = tertiaryBrush,
                Width = StreakGutter - StreakSpacing,
            };
            Canvas.SetLeft(label, 0);
            Canvas.SetTop(label, gridTop + row * (StreakCell + StreakSpacing) + (StreakCell - 11) / 2);
            StreakCanvas.Children.Add(label);
        }

        foreach (var monthLabel in streak.MonthLabels)
        {
            var text = new TextBlock
            {
                Text = monthLabel.Text,
                FontSize = 11,
                Foreground = tertiaryBrush,
            };
            Canvas.SetLeft(text, StreakGutter + monthLabel.ColumnIndex * (StreakCell + StreakSpacing));
            Canvas.SetTop(text, 0);
            StreakCanvas.Children.Add(text);
        }

        var maxCount = 1;
        foreach (var column in streak.Columns)
        {
            foreach (var day in column)
            {
                if (day is not null) maxCount = Math.Max(maxCount, day.Count);
            }
        }

        for (var week = 0; week < streak.Columns.Count; week++)
        {
            var column = streak.Columns[week];
            for (var row = 0; row < 7; row++)
            {
                var day = row < column.Count ? column[row] : null;
                var cell = new Border
                {
                    Width = StreakCell,
                    Height = StreakCell,
                    CornerRadius = new CornerRadius(2),
                };

                if (day is not null && day.Count > 0)
                {
                    var intensity = Math.Min(day.Count / (double)maxCount, 1.0);
                    var alpha = (byte)Math.Round((0.25 + intensity * 0.75) * 255);
                    cell.Background = new SolidColorBrush(Color.FromArgb(alpha, roseColor.R, roseColor.G, roseColor.B));
                }
                else
                {
                    cell.Background = surfaceSecondaryBrush;
                }

                if (day is not null && streak.CurrentStreakDates.Contains(day.Date))
                {
                    cell.BorderBrush = roseBrush;
                    cell.BorderThickness = new Thickness(1.5);
                }

                Canvas.SetLeft(cell, StreakGutter + week * (StreakCell + StreakSpacing));
                Canvas.SetTop(cell, gridTop + row * (StreakCell + StreakSpacing));
                StreakCanvas.Children.Add(cell);
            }
        }
    }
}
