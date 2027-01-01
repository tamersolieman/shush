namespace Shush.Core.Support;

/// <summary>One app's share of dictation runs, ranked by count. Mirrors <c>AppUsage</c> (private in <c>StatsDashboard.swift</c>).</summary>
public sealed record AppUsage(string Name, string? BundleId, int RunCount, double Fraction);

/// <summary>One calendar day in a streak grid window. Mirrors <c>StreakDay</c>.</summary>
public sealed record StreakDay(DateTime Date, int Count);

/// <summary>A month label positioned above a streak-grid column. Mirrors <c>MonthLabel</c>.</summary>
public sealed record MonthLabel(int ColumnIndex, string Text);

/// <summary>
/// One page of the GitHub-style streak calendar. Mirrors <c>StreakInfo</c>.
/// <see cref="Columns"/> is Sunday-first (row 0 = Sunday), oldest week to newest, matching a
/// GitHub contribution graph — see <c>StreakGrid</c> in <c>StatsDashboard.swift</c>.
/// </summary>
public sealed record StreakInfo(
    IReadOnlyList<IReadOnlyList<StreakDay?>> Columns,
    IReadOnlyList<MonthLabel> MonthLabels,
    int Current,
    int Longest,
    IReadOnlySet<DateTime> CurrentStreakDates,
    bool CanGoOlder);

/// <summary>One point of the last-6-months bar chart. Mirrors <c>MonthPoint</c>.</summary>
public sealed record MonthPoint(string Key, string Label, int Words, double Fraction);

/// <summary>One weekday's share of all-time recordings, Monday-first. Mirrors <c>WeekdayCount</c>.</summary>
public sealed record WeekdayCount(string Label, int Count, double Fraction);

/// <summary>
/// Computed-properties layer over a <see cref="LifetimeStats"/> snapshot, feeding the
/// Dashboard page. Mirrors <c>DictationStats</c> (private in <c>StatsDashboard.swift</c>).
/// Lives in <c>Shush.Core</c> rather than <c>Shush.App</c> so this date/ratio math — the
/// least trivial part of the port — can be unit tested without a UI test host; see
/// <c>Shush.Core.Tests/DictationStatsTests.cs</c>.
/// </summary>
public sealed class DictationStats(LifetimeStats stats)
{
    private static readonly string[] MondayFirstLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

    public LifetimeStats Stats { get; } = stats;

    public int TotalRuns => Stats.TotalRuns;
    public int TotalWords => Stats.TotalWords;
    public int WordsCorrected => Stats.WordsCorrected;
    public int DictionaryFixes => Stats.DictionaryFixes;

    public double WordsPerMinute
    {
        get
        {
            var totalMinutes = Stats.TotalAudioSeconds / 60;
            return totalMinutes > 0.05 ? Stats.TotalWords / totalMinutes : 0;
        }
    }

    /// <summary>
    /// This calendar month's words vs last month's, as a percent change. Null until there's a
    /// previous month to compare against.
    /// </summary>
    public double? MonthOverMonth(DateTime? now = null)
    {
        var today = (now ?? DateTime.Now).Date;
        var thisMonthStart = new DateTime(today.Year, today.Month, 1);
        var lastMonthStart = thisMonthStart.AddMonths(-1);

        var thisMonth = Stats.MonthWords.GetValueOrDefault(LifetimeStatsStore.MonthKey(thisMonthStart));
        var lastMonth = Stats.MonthWords.GetValueOrDefault(LifetimeStatsStore.MonthKey(lastMonthStart));
        if (lastMonth <= 0) return null;
        return (thisMonth - lastMonth) / (double)lastMonth * 100;
    }

    /// <summary>"14.2h", or minutes once under an hour — total time spent dictating, lifetime.</summary>
    public string TotalTimeFormatted
    {
        get
        {
            var hours = Stats.TotalAudioSeconds / 3600;
            if (hours >= 1) return $"{hours.ToString("F1")}h";
            return $"{Math.Max((int)(Stats.TotalAudioSeconds / 60), 0)}m";
        }
    }

    public int AvgWordsPerSession =>
        Stats.TotalRuns > 0 ? (int)Math.Round(Stats.TotalWords / (double)Stats.TotalRuns) : 0;

    /// <summary>
    /// Share of dictated words the dictionary had to auto-correct — the inverse of this is
    /// shown as "accuracy".
    /// </summary>
    public double CorrectionRatePercent =>
        Stats.TotalWords > 0 ? Stats.WordsCorrected / (double)Stats.TotalWords * 100 : 0;

    public IReadOnlyList<AppUsage> AppUsage()
    {
        var tallies = Stats.AppTallies.Values.ToList();
        if (tallies.Count == 0) return [];
        var total = tallies.Sum(t => t.Count);
        return tallies
            .Select(t => new AppUsage(t.Name, t.BundleId, t.Count, total > 0 ? t.Count / (double)total : 0))
            .OrderByDescending(a => a.RunCount)
            .ToList();
    }

    /// <summary>
    /// The last 6 calendar months' word counts, oldest first, each normalized against the
    /// tallest month in the window for bar heights.
    /// </summary>
    public IReadOnlyList<MonthPoint> MonthlyTrend(DateTime? now = null)
    {
        var today = now ?? DateTime.Now;
        var points = new List<(string Key, string Label, int Words)>();
        for (var offset = 5; offset >= 0; offset--)
        {
            var date = today.AddMonths(-offset);
            var key = LifetimeStatsStore.MonthKey(date);
            points.Add((key, date.ToString("MMM"), Stats.MonthWords.GetValueOrDefault(key)));
        }

        var maxWords = Math.Max(points.Count > 0 ? points.Max(p => p.Words) : 1, 1);
        return points
            .Select(p => new MonthPoint(p.Key, p.Label, p.Words, p.Words / (double)maxWords))
            .ToList();
    }

    /// <summary>
    /// Every recorded day's count, bucketed by weekday (Monday first) and summed across all
    /// history — which day of the week you tend to dictate most.
    /// </summary>
    public IReadOnlyList<WeekdayCount> BusiestWeekdays()
    {
        var totals = new int[7]; // Mon = 0 ... Sun = 6
        foreach (var (key, count) in Stats.DayCounts)
        {
            var date = LifetimeStatsStore.DateFromDayKey(key);
            if (date is null) continue;
            var sundayFirst = (int)date.Value.DayOfWeek; // Sun = 0
            totals[(sundayFirst + 6) % 7] += count;
        }

        var maxTotal = Math.Max(totals.Length > 0 ? totals.Max() : 1, 1);
        return Enumerable.Range(0, 7)
            .Select(i => new WeekdayCount(MondayFirstLabels[i], totals[i], totals[i] / (double)maxTotal))
            .ToList();
    }

    /// <summary>
    /// GitHub-style streak: every calendar day in the visible window, how many recordings
    /// happened ("were you here" not "did you inject text"), plus the current and longest
    /// consecutive-day runs across all history. Built from the lifetime day-count tally, so
    /// deleted entries don't erase the streak.
    ///
    /// <paramref name="page"/> pages the visible window back one full width (0 = the most
    /// recent weeks, ending today). Current/longest streak and the current-streak outline are
    /// always computed against *all* history, independent of which page is showing.
    /// </summary>
    public StreakInfo Streak(int page, int weeksSpanned = 20, DateTime? now = null)
    {
        var counts = new Dictionary<DateTime, int>();
        foreach (var (key, value) in Stats.DayCounts)
        {
            var date = LifetimeStatsStore.DateFromDayKey(key);
            if (date is null) continue;
            counts[date.Value.Date] = value;
        }

        var today = (now ?? DateTime.Now).Date;
        var windowEnd = today.AddDays(-page * weeksSpanned * 7);
        var start = windowEnd.AddDays(-(weeksSpanned * 7 - 1));

        var days = new List<StreakDay>();
        for (var cursor = start; cursor <= windowEnd; cursor = cursor.AddDays(1))
        {
            days.Add(new StreakDay(cursor, counts.GetValueOrDefault(cursor)));
        }

        var columns = new List<StreakDay?[]>(weeksSpanned);
        for (var w = 0; w < weeksSpanned; w++) columns.Add(new StreakDay?[7]);

        foreach (var day in days)
        {
            var weekday = (int)day.Date.DayOfWeek; // Sun = 0
            var daysFromStart = (day.Date - start).Days;
            var week = daysFromStart / 7;
            if (week < 0 || week >= columns.Count) continue;
            columns[week][weekday] = day;
        }

        var monthLabels = new List<MonthLabel>();
        int? lastMonth = null;
        for (var index = 0; index < columns.Count; index++)
        {
            var first = columns[index].FirstOrDefault(d => d is not null);
            if (first is null) continue;
            var month = first.Date.Month;
            if (index == 0 || month != lastMonth)
            {
                monthLabels.Add(new MonthLabel(index, first.Date.ToString("MMM")));
            }
            lastMonth = month;
        }

        // Longest run over *all* history, not just the visible window.
        var activeDays = counts.Keys.OrderBy(d => d).ToList();
        var longest = 0;
        var run = 0;
        DateTime? previous = null;
        foreach (var day in activeDays)
        {
            run = previous is not null && previous.Value.AddDays(1) == day ? run + 1 : 1;
            longest = Math.Max(longest, run);
            previous = day;
        }

        // Current streak: consecutive active days ending today (or yesterday, so a streak
        // isn't reported broken before today has actually ended).
        var current = 0;
        var currentStreakDates = new HashSet<DateTime>();
        var probe = counts.ContainsKey(today) ? today : today.AddDays(-1);
        while (counts.ContainsKey(probe))
        {
            current += 1;
            currentStreakDates.Add(probe);
            probe = probe.AddDays(-1);
        }

        var earliestActive = activeDays.Count > 0 ? activeDays[0] : (DateTime?)null;
        var canGoOlder = earliestActive is not null && earliestActive.Value < start;

        return new StreakInfo(
            columns,
            monthLabels,
            current,
            longest,
            currentStreakDates,
            canGoOlder);
    }
}
