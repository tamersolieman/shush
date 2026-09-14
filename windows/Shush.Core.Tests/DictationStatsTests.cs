using Shush.Core.Support;

namespace Shush.Core.Tests;

/// <summary>
/// Exercises <see cref="DictationStats"/>' date/ratio math — the streak calendar, monthly
/// trend, and month-over-month comparisons — independently of the file-backed
/// <see cref="LifetimeStatsStore"/> singleton, which needs a real Windows filesystem. Also
/// covers <see cref="LifetimeStatsStore"/>'s pure key-formatting helpers.
/// </summary>
public class DictationStatsTests
{
    [Fact]
    public void DayKeyFormatsAsYyyyMmDd()
    {
        var date = new DateTime(2026, 1, 5, 0, 0, 0, DateTimeKind.Local);
        Assert.Equal("2026-01-05", LifetimeStatsStore.DayKey(date));
    }

    [Fact]
    public void MonthKeyFormatsAsYyyyMm()
    {
        var date = new DateTime(2026, 1, 5, 0, 0, 0, DateTimeKind.Local);
        Assert.Equal("2026-01", LifetimeStatsStore.MonthKey(date));
    }

    [Fact]
    public void DateFromDayKeyRoundTrips()
    {
        var date = LifetimeStatsStore.DateFromDayKey("2026-03-14");
        Assert.Equal(new DateTime(2026, 3, 14), date);
    }

    [Theory]
    [InlineData("not-a-date")]
    [InlineData("2026-13")]
    [InlineData("")]
    public void DateFromDayKeyRejectsMalformedKeys(string key)
    {
        Assert.Null(LifetimeStatsStore.DateFromDayKey(key));
    }

    [Fact]
    public void MonthOverMonthIsNullWithoutAPreviousMonth()
    {
        var now = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats { MonthWords = { ["2026-06"] = 500 } };
        var result = new DictationStats(stats).MonthOverMonth(now);
        Assert.Null(result);
    }

    [Fact]
    public void MonthOverMonthComputesPercentChange()
    {
        var now = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats { MonthWords = { ["2026-05"] = 200, ["2026-06"] = 300 } };
        var result = new DictationStats(stats).MonthOverMonth(now);
        Assert.NotNull(result);
        Assert.Equal(50.0, result!.Value, precision: 5);
    }

    [Fact]
    public void TotalTimeFormattedUsesMinutesUnderAnHour()
    {
        var stats = new LifetimeStats { TotalAudioSeconds = 90 };
        Assert.Equal("1m", new DictationStats(stats).TotalTimeFormatted);
    }

    [Fact]
    public void TotalTimeFormattedUsesHoursAtOrOverAnHour()
    {
        var stats = new LifetimeStats { TotalAudioSeconds = 5400 }; // 1.5h
        Assert.Equal("1.5h", new DictationStats(stats).TotalTimeFormatted);
    }

    [Fact]
    public void AppUsageSortsDescendingByCountAndComputesFractions()
    {
        var stats = new LifetimeStats
        {
            AppTallies =
            {
                ["a"] = new AppTally { Name = "Alpha", Count = 1 },
                ["b"] = new AppTally { Name = "Beta", Count = 3 },
            },
        };

        var usage = new DictationStats(stats).AppUsage();
        Assert.Equal(2, usage.Count);
        Assert.Equal("Beta", usage[0].Name);
        Assert.Equal(0.75, usage[0].Fraction, precision: 5);
        Assert.Equal("Alpha", usage[1].Name);
        Assert.Equal(0.25, usage[1].Fraction, precision: 5);
    }

    [Fact]
    public void MonthlyTrendReturnsLast6MonthsOldestFirstNormalized()
    {
        var now = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats
        {
            MonthWords =
            {
                ["2026-01"] = 100,
                ["2026-06"] = 400,
            },
        };

        var trend = new DictationStats(stats).MonthlyTrend(now);
        Assert.Equal(6, trend.Count);
        Assert.Equal("Jan", trend[0].Label);
        Assert.Equal("Jun", trend[5].Label);
        Assert.Equal(100, trend[0].Words);
        Assert.Equal(400, trend[5].Words);
        Assert.Equal(1.0, trend[5].Fraction, precision: 5); // busiest month normalizes to 1.0
        Assert.Equal(0.25, trend[0].Fraction, precision: 5);
    }

    [Fact]
    public void BusiestWeekdaysBucketMondayFirst()
    {
        // 2026-01-05 is a Monday; 2026-01-11 is a Sunday.
        var stats = new LifetimeStats
        {
            DayCounts =
            {
                ["2026-01-05"] = 3, // Monday
                ["2026-01-11"] = 1, // Sunday
            },
        };

        var weekdays = new DictationStats(stats).BusiestWeekdays();
        Assert.Equal("Mon", weekdays[0].Label);
        Assert.Equal(3, weekdays[0].Count);
        Assert.Equal("Sun", weekdays[6].Label);
        Assert.Equal(1, weekdays[6].Count);
    }

    [Fact]
    public void StreakComputesCurrentAndLongestAcrossAGap()
    {
        var today = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats
        {
            DayCounts =
            {
                // A 3-day streak that ended, a gap, then a 2-day streak ending today.
                [LifetimeStatsStore.DayKey(today.AddDays(-10))] = 1,
                [LifetimeStatsStore.DayKey(today.AddDays(-9))] = 1,
                [LifetimeStatsStore.DayKey(today.AddDays(-8))] = 1,
                [LifetimeStatsStore.DayKey(today.AddDays(-1))] = 1,
                [LifetimeStatsStore.DayKey(today)] = 1,
            },
        };

        var streak = new DictationStats(stats).Streak(page: 0, weeksSpanned: 8, now: today);
        Assert.Equal(2, streak.Current);
        Assert.Equal(3, streak.Longest);
        Assert.Contains(today.Date, streak.CurrentStreakDates);
        Assert.Contains(today.AddDays(-1).Date, streak.CurrentStreakDates);
        Assert.DoesNotContain(today.AddDays(-8).Date, streak.CurrentStreakDates);
    }

    [Fact]
    public void StreakCurrentCountsYesterdayWhenTodayHasNoEntryYet()
    {
        var today = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats
        {
            DayCounts = { [LifetimeStatsStore.DayKey(today.AddDays(-1))] = 1 },
        };

        var streak = new DictationStats(stats).Streak(page: 0, weeksSpanned: 8, now: today);
        Assert.Equal(1, streak.Current);
    }

    [Fact]
    public void StreakCanGoOlderReflectsWhetherHistoryPredatesTheWindow()
    {
        var today = new DateTime(2026, 6, 15);
        var stats = new LifetimeStats
        {
            DayCounts = { [LifetimeStatsStore.DayKey(today.AddDays(-100))] = 1 },
        };

        // A narrow window (2 weeks) doesn't reach 100 days back, so paging further should be allowed.
        var narrow = new DictationStats(stats).Streak(page: 0, weeksSpanned: 2, now: today);
        Assert.True(narrow.CanGoOlder);

        // A wide window (30 weeks = 210 days) already covers the entire history.
        var wide = new DictationStats(stats).Streak(page: 0, weeksSpanned: 30, now: today);
        Assert.False(wide.CanGoOlder);
    }

    [Fact]
    public void StreakColumnsAreSundayFirst()
    {
        var today = new DateTime(2026, 1, 5); // Monday
        var stats = new LifetimeStats { DayCounts = { [LifetimeStatsStore.DayKey(today)] = 1 } };

        var streak = new DictationStats(stats).Streak(page: 0, weeksSpanned: 1, now: today);
        var lastColumn = streak.Columns[^1];
        // Row 0 = Sunday ... row 1 = Monday: the recorded Monday's count must land on row 1,
        // not row 0 — every day in the window gets a cell (count 0 where nothing happened),
        // so the un-recorded Sunday is still non-null, just with Count == 0.
        Assert.Equal(0, lastColumn[0]?.Count ?? 0);
        Assert.NotNull(lastColumn[1]);
        Assert.Equal(today.Date, lastColumn[1]!.Date);
        Assert.Equal(1, lastColumn[1]!.Count);
    }
}
