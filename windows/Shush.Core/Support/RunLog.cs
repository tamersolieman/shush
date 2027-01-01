using System.IO;
using System.Text.Json;
using Shush.Dictionary;

namespace Shush.Core.Support;

/// <summary>One completed dictation. Mirrors <c>DictationRun.swift</c>.</summary>
public sealed record DictationRun(
    DateTime Date,
    string Engine,
    double AudioSeconds,
    double ProcessSeconds,
    string Text,
    Guid? Id = null,
    string? Group = null,
    IReadOnlyList<AppliedCorrection>? Corrections = null,
    string? AppName = null,
    string? AppBundleId = null)
{
    public Guid RunId => Id ?? Guid.Empty;
    public double RealtimeFactor => AudioSeconds / Math.Max(ProcessSeconds, 0.0001);
    public int Characters => Text.Length;
    public int WordCount => Text.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length;
}

/// <summary>
/// Appends every dictation to a JSONL file. Mirrors <c>RunLog.swift</c>'s persistence and
/// retention logic; the HTML dashboard generation (<c>DashboardHTML.swift</c>) is a Phase 3
/// UI concern, ported separately.
/// </summary>
public static class RunLog
{
    public static string Directory
    {
        get
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush");
            System.IO.Directory.CreateDirectory(dir);
            return dir;
        }
    }

    private static string RunsPath => Path.Combine(Directory, "runs.jsonl");

    private static readonly JsonSerializerOptions JsonOptions = new() { PropertyNamingPolicy = null };

    /// <summary>A transcript was added, changed or removed on this PC.</summary>
    public static event Action? Edited;

    /// <summary>Sync reads the file from its own thread.</summary>
    private static readonly object Gate = new();

    public static void Record(DictationRun run)
    {
        lock (Gate)
        {
            Append(run);
            LifetimeStatsStore.Shared.Record(run);
            EnforceRetention();
        }
        Edited?.Invoke();
    }

    /// <summary>Changes a transcript's words, after a fix.</summary>
    public static void Update(Guid id, string text)
    {
        lock (Gate)
        {
            var runs = Load();
            var index = runs.FindIndex(r => r.RunId == id);
            if (index < 0) return;
            runs[index] = runs[index] with { Text = text, Id = id };
            Rewrite(runs);
        }
        Edited?.Invoke();
    }

    private static string OtherDevicesPath => Path.Combine(Directory, "remote-runs.json");

    /// <summary>Transcripts from the user's other devices. Read only.</summary>
    public static List<SyncRun> OtherDevices()
    {
        try
        {
            return JsonSerializer.Deserialize<List<SyncRun>>(File.ReadAllText(OtherDevicesPath), SyncJson.Options) ?? [];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return [];
        }
    }

    public static void SetOtherDevices(List<SyncRun> runs) =>
        File.WriteAllText(OtherDevicesPath, JsonSerializer.Serialize(runs, SyncJson.Options));

    public static SyncRun ToSync(DictationRun run) => new(
        run.RunId, run.Date, run.Engine, run.AudioSeconds, run.ProcessSeconds, run.Text,
        run.Corrections?.ToList(), run.AppName, run.AppBundleId);

    private static void Append(DictationRun run)
    {
        if (run.Id is null) run = run with { Id = Guid.NewGuid() };
        var line = JsonSerializer.Serialize(run, JsonOptions) + "\n";
        File.AppendAllText(RunsPath, line);
    }

    public static List<DictationRun> Load()
    {
        lock (Gate) return Read();
    }

    private static List<DictationRun> Read()
    {
        if (!File.Exists(RunsPath)) return [];
        var result = new List<DictationRun>();
        foreach (var line in File.ReadLines(RunsPath))
        {
            if (line.Length == 0) continue;
            try
            {
                var run = JsonSerializer.Deserialize<DictationRun>(line, JsonOptions);
                // A line written before ids were saved gets one made from the line, the same every time.
                if (run is not null) result.Add(run.Id is null ? run with { Id = IdFor(line) } : run);
            }
            catch { /* skip a malformed line rather than losing the rest of the history */ }
        }
        return result;
    }

    private static Guid IdFor(string line) =>
        new(System.Security.Cryptography.MD5.HashData(System.Text.Encoding.UTF8.GetBytes(line)));

    public static void Delete(Guid id)
    {
        lock (Gate) Rewrite(Load().Where(r => r.RunId != id).ToList());
        Edited?.Invoke();
    }

    public static void DeleteGroup(string group)
    {
        lock (Gate) Rewrite(Load().Where(r => r.Group != group).ToList());
    }

    public static void Clear()
    {
        if (File.Exists(RunsPath)) File.Delete(RunsPath);
    }

    private static void Rewrite(List<DictationRun> runs)
    {
        var body = string.Join("\n", runs.Select(r => JsonSerializer.Serialize(r, JsonOptions)));
        File.WriteAllText(RunsPath, runs.Count == 0 ? "" : body + "\n");
    }

    /// <summary>
    /// Purges entries past <see cref="Settings.AutoDeleteInterval"/>, then trims down to
    /// <see cref="Settings.HistoryLimit"/> most-recent entries.
    /// </summary>
    public static void EnforceRetention()
    {
        lock (Gate) Trim();
    }

    private static void Trim()
    {
        var runs = Load();
        var before = runs.Count;

        var maxAge = Settings.Shared.AutoDeleteInterval.MaxAge();
        if (maxAge is not null)
        {
            var cutoff = DateTime.UtcNow - maxAge.Value;
            runs = runs.Where(r => r.Date >= cutoff).ToList();
        }

        var limit = Settings.Shared.HistoryLimit;
        if (limit > 0 && runs.Count > limit)
        {
            runs = runs.Skip(runs.Count - limit).ToList();
        }

        if (runs.Count != before) Rewrite(runs);
    }
}
