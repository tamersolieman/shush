using System.IO;
using System.Text.Json;
using Shush.Dictionary;

namespace Shush.Core.Support;

/// <summary>One app's tally of dictation runs. Mirrors <c>LifetimeStats.AppTally</c>.</summary>
public sealed class AppTally
{
    public string Name { get; set; } = "";
    public string? BundleId { get; set; }
    public int Count { get; set; }
}

/// <summary>
/// Cumulative usage counters that survive history deletion — the History Limit, Auto-Delete
/// Recordings, and the manual trash button all remove entries from <see cref="RunLog"/>, but
/// the dashboard's lifetime numbers (total words, streak, desktop usage, …) are meant to keep
/// growing regardless. So this is a separate, append-only record: every recorded run adds to
/// it once and nothing ever subtracts. Mirrors <c>LifetimeStats.swift</c>.
/// </summary>
public sealed class LifetimeStats
{
    public int TotalRuns { get; set; }
    public int TotalWords { get; set; }
    public double TotalAudioSeconds { get; set; }
    public int DictionaryFixes { get; set; }
    public int WordsCorrected { get; set; }

    /// <summary>Keyed by bundle id (or app name when no bundle id was captured).</summary>
    public Dictionary<string, AppTally> AppTallies { get; set; } = new();

    /// <summary>
    /// Keyed by "yyyy-MM-dd" — every recording counts here, since the streak tracks "were you
    /// here" rather than "was text injected".
    /// </summary>
    public Dictionary<string, int> DayCounts { get; set; } = new();

    /// <summary>Keyed by "yyyy-MM" — injected runs only, for month-over-month.</summary>
    public Dictionary<string, int> MonthWords { get; set; } = new();
}

/// <summary>
/// Local-only lifetime stats singleton, following this repo's <c>Settings.Shared</c> /
/// <c>DictionaryStore.Shared</c> convention: one plain JSON file under
/// <c>%LOCALAPPDATA%\Shush\</c> (the Swift original uses <c>UserDefaults</c>, but every other
/// store in this port uses a plain file, so this does too).
///
/// Deliberate scope cut vs. <c>LifetimeStats.swift</c>: no <c>merged</c> (this device's stats
/// plus other synced devices' snapshots) and no <c>SyncEngine.scheduleStatsPush()</c> call on
/// every record — that's Phase 6 (Drive sync), not started yet. <see cref="Current"/> is the
/// only view of the data; callers that would have read Swift's <c>merged</c> should read
/// <see cref="Current"/> instead.
/// </summary>
public sealed class LifetimeStatsStore
{
    private static readonly Lazy<LifetimeStatsStore> LazyShared = new(() => new LifetimeStatsStore());
    public static LifetimeStatsStore Shared => LazyShared.Value;

    public LifetimeStats Current { get; private set; }

    private static string OtherDevicesPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "remote-stats.json");

    private List<SyncStats> _others = LoadOthers();

    private static List<SyncStats> LoadOthers()
    {
        try
        {
            return JsonSerializer.Deserialize<List<SyncStats>>(File.ReadAllText(OtherDevicesPath), SyncJson.Options) ?? [];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return [];
        }
    }

    public void SetOtherDevices(List<SyncStats> others)
    {
        _others = others;
        File.WriteAllText(OtherDevicesPath, JsonSerializer.Serialize(others, SyncJson.Options));
    }

    public SyncStats ToSync() => new(
        Current.TotalRuns, Current.TotalWords, Current.TotalAudioSeconds, Current.DictionaryFixes, Current.WordsCorrected,
        Current.AppTallies.ToDictionary(t => t.Key, t => new SyncAppTally(t.Value.Name, t.Value.Count, t.Value.BundleId)),
        new(Current.DayCounts), new(Current.MonthWords));

    /// <summary>This PC's totals plus every other device's.</summary>
    public LifetimeStats Merged
    {
        get
        {
            var merged = new LifetimeStats();
            foreach (var stats in _others.Prepend(ToSync()))
            {
                merged.TotalRuns += stats.TotalRuns;
                merged.TotalWords += stats.TotalWords;
                merged.TotalAudioSeconds += stats.TotalAudioSeconds;
                merged.DictionaryFixes += stats.DictionaryFixes;
                merged.WordsCorrected += stats.WordsCorrected;
                foreach (var (day, count) in stats.DayCounts ?? [])
                {
                    merged.DayCounts[day] = merged.DayCounts.GetValueOrDefault(day) + count;
                }
                foreach (var (month, words) in stats.MonthWords ?? [])
                {
                    merged.MonthWords[month] = merged.MonthWords.GetValueOrDefault(month) + words;
                }
                foreach (var (id, tally) in stats.AppTallies ?? [])
                {
                    if (!merged.AppTallies.TryGetValue(id, out var total))
                    {
                        merged.AppTallies[id] = total = new AppTally { Name = tally.Name, BundleId = tally.BundleId };
                    }
                    total.Count += tally.Count;
                }
            }
            return merged;
        }
    }

    private static string FilePath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "lifetime-stats.json");

    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    private LifetimeStatsStore()
    {
        Current = Load();
    }

    private static LifetimeStats Load()
    {
        try
        {
            var json = File.ReadAllText(FilePath);
            return JsonSerializer.Deserialize<LifetimeStats>(json, JsonOptions) ?? new LifetimeStats();
        }
        catch
        {
            return new LifetimeStats();
        }
    }

    /// <summary>
    /// Folds one completed run into the lifetime totals. Call once per run, at the point it's
    /// recorded — never on delete, trim, or clear.
    /// </summary>
    public void Record(DictationRun run)
    {
        var stats = Current;
        stats.TotalRuns += 1;

        var dayKey = DayKey(run.Date);
        stats.DayCounts[dayKey] = stats.DayCounts.GetValueOrDefault(dayKey) + 1;

        stats.TotalWords += run.WordCount;
        stats.TotalAudioSeconds += run.AudioSeconds;
        stats.DictionaryFixes += run.Corrections?.Count ?? 0;
        stats.WordsCorrected += run.Corrections?.Sum(c => c.Count) ?? 0;

        var monthKey = MonthKey(run.Date);
        stats.MonthWords[monthKey] = stats.MonthWords.GetValueOrDefault(monthKey) + run.WordCount;

        if (run.AppName is { } name)
        {
            var id = run.AppBundleId ?? name;
            if (!stats.AppTallies.TryGetValue(id, out var tally))
            {
                tally = new AppTally { Name = name, BundleId = run.AppBundleId, Count = 0 };
                stats.AppTallies[id] = tally;
            }
            tally.Count += 1;
        }

        Save(stats);
    }

    private void Save(LifetimeStats stats)
    {
        var dir = Path.GetDirectoryName(FilePath)!;
        Directory.CreateDirectory(dir);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(stats, JsonOptions));
        Current = stats;
    }

    /// <summary>
    /// Day-bucket key, in the user's own local calendar day — same semantics as the Swift
    /// side's <c>Calendar.current</c> (which is always local). A UTC-stamped
    /// <see cref="DictationRun.Date"/> is converted first; a value that's already wall-clock
    /// local (e.g. built from <see cref="DateTime.Now"/> for "today") is used as-is — calling
    /// <see cref="DateTime.ToLocalTime"/> on an already-local/unspecified value would
    /// (incorrectly) treat it as UTC and shift it again.
    /// </summary>
    public static string DayKey(DateTime date) => AsLocal(date).ToString("yyyy-MM-dd");

    public static string MonthKey(DateTime date) => AsLocal(date).ToString("yyyy-MM");

    private static DateTime AsLocal(DateTime date) => date.Kind == DateTimeKind.Utc ? date.ToLocalTime() : date;

    /// <summary>Inverse of <see cref="DayKey"/> — for rebuilding a date from the persisted string key.</summary>
    public static DateTime? DateFromDayKey(string key)
    {
        var parts = key.Split('-');
        if (parts.Length != 3) return null;
        if (!int.TryParse(parts[0], out var year) ||
            !int.TryParse(parts[1], out var month) ||
            !int.TryParse(parts[2], out var day))
        {
            return null;
        }

        try
        {
            return new DateTime(year, month, day);
        }
        catch
        {
            return null;
        }
    }
}
