using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.Core.Sync;

/// <summary>
/// Keeps the dictionary, snippets, transcripts, stats and the shared settings in step with the
/// Mac through Drive. Mirrors <c>SyncEngine.swift</c>, with one difference: settings are only
/// ever edited in place, so nothing the Mac alone understands is lost.
/// </summary>
public sealed class SyncEngine
{
    public static SyncEngine Shared { get; } = new();

    private sealed class State
    {
        public string DeviceId { get; set; } = Guid.NewGuid().ToString().ToUpperInvariant();
        public Dictionary<string, DateTime> LastSeen { get; set; } = [];
        public HashSet<string> Dirty { get; set; } = [];
        public string SharedSettings { get; set; } = "";
        public string RunsSignature { get; set; } = "";
    }

    private static string StatePath => Path.Combine(RunLog.Directory, "sync-state.json");

    private readonly State _state = LoadState();
    private readonly SemaphoreSlim _running = new(1, 1);
    private System.Threading.Timer? _timer;
    private System.Threading.Timer? _debounce;

    /// <summary>Raised after a pass, from a background thread.</summary>
    public event Action? Changed;
    public string? LastError { get; private set; }
    public DateTime? LastSync { get; private set; }

    private static State LoadState()
    {
        try
        {
            return JsonSerializer.Deserialize<State>(File.ReadAllText(StatePath)) ?? new State();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return new State();
        }
    }

    private void SaveState() => File.WriteAllText(StatePath, JsonSerializer.Serialize(_state));

    /// <summary>Call once at launch: syncs now, every five minutes, and a few seconds after an edit.</summary>
    public void Start()
    {
        SaveState(); // keeps the new device id
        DictionaryStore.Shared.Edited += () => NoteChange("dictionary");
        SnippetStore.Shared.Edited += () => NoteChange("snippets");
        RunLog.Edited += () => NoteChange("runs");
        Settings.Changed += () => Soon();
        _timer = new System.Threading.Timer(_ => _ = SyncAsync(), null, TimeSpan.FromSeconds(5), TimeSpan.FromMinutes(5));
    }

    private void NoteChange(string kind)
    {
        lock (_state) _state.Dirty.Add(kind);
        Soon();
    }

    private void Soon()
    {
        if (!Settings.Shared.SyncEnabled) return;
        _debounce ??= new System.Threading.Timer(_ => _ = SyncAsync());
        _debounce.Change(TimeSpan.FromSeconds(3), Timeout.InfiniteTimeSpan);
    }

    public async Task SyncAsync()
    {
        if (!Settings.Shared.SyncEnabled || !GoogleAuth.IsSignedIn) return;
        if (!await _running.WaitAsync(0)) return;
        using var limit = new CancellationTokenSource(TimeSpan.FromMinutes(3));
        string? failure = null;
        try
        {
            foreach (var pass in new Func<CancellationToken, Task>[]
                { SettingsPassAsync, DictionaryPassAsync, SnippetsPassAsync, StatsPassAsync, RunsPassAsync })
            {
                try
                {
                    await pass(limit.Token);
                }
                catch (Exception ex)
                {
                    Log.App.Error("Sync failed", ex);
                    failure = ex.Message;
                }
            }
            LastError = failure;
            if (failure is null) LastSync = DateTime.Now;
            lock (_state) SaveState();
        }
        finally
        {
            _running.Release();
        }
        Changed?.Invoke();
    }

    private DateTime? Seen(string kind) => _state.LastSeen.TryGetValue(kind, out var at) ? at : null;

    private static T? Parse<T>(string? json) where T : class =>
        json is null ? null : JsonSerializer.Deserialize<T>(json, SyncJson.Options);

    private static string Write<T>(T payload) => JsonSerializer.Serialize(payload, SyncJson.Options);

    private static DateTime Now()
    {
        var now = DateTime.UtcNow;
        return now.AddTicks(-(now.Ticks % TimeSpan.TicksPerSecond));
    }

    private void Agreed(string kind, DateTime at)
    {
        _state.LastSeen[kind] = at;
    }

    /// <summary>Uploads, keeping the edit marked if the upload fails.</summary>
    private async Task PushAsync(string kind, Func<DateTime, Task> upload)
    {
        bool had;
        lock (_state) had = _state.Dirty.Remove(kind);
        var stamp = Now();
        try
        {
            await upload(stamp);
            Agreed(kind, stamp);
        }
        catch
        {
            if (had) lock (_state) _state.Dirty.Add(kind);
            throw;
        }
    }

    private async Task DictionaryPassAsync(CancellationToken cancel)
    {
        var store = DictionaryStore.Shared;
        var remote = Parse<DictionaryPayload>(await DriveClient.ReadAsync("dictionary.json", cancel));
        var action = SyncDecision.Decide(
            remote?.UpdatedAt, Seen("dictionary"), _state.Dirty.Contains("dictionary"), store.Entries.Count > 0);
        if (action == SyncAction.Pull)
        {
            store.ApplyRemote(remote!.FileText);
            Agreed("dictionary", remote.UpdatedAt);
        }
        if (action is SyncAction.Merge && remote is not null) store.Merge(remote.FileText);
        if (action is SyncAction.Push or SyncAction.Merge)
        {
            await PushAsync("dictionary", stamp => DriveClient.WriteAsync("dictionary.json", Write(new DictionaryPayload(
                stamp, _state.DeviceId, string.Join("\n", store.Entries.Select(e => e.FileLine)))), null, cancel));
        }
    }

    private async Task SnippetsPassAsync(CancellationToken cancel)
    {
        var store = SnippetStore.Shared;
        var remote = Parse<SnippetsPayload>(await DriveClient.ReadAsync("snippets.json", cancel));
        var action = SyncDecision.Decide(
            remote?.UpdatedAt, Seen("snippets"), _state.Dirty.Contains("snippets"), store.Items.Count > 0);
        if (action == SyncAction.Pull)
        {
            store.ApplyRemote(SnippetFile.Encode(remote!.Snippets));
            Agreed("snippets", remote.UpdatedAt);
        }
        if (action == SyncAction.Merge && remote is not null)
        {
            // Every cue from either side, and this PC's text where both have the same cue.
            store.ApplyRemote(SnippetFile.Encode(SnippetFile.Merge(store.Items, remote.Snippets)));
        }
        if (action is SyncAction.Push or SyncAction.Merge)
        {
            await PushAsync("snippets", stamp => DriveClient.WriteAsync("snippets.json", Write(new SnippetsPayload(
                stamp, _state.DeviceId, store.Items.ToList())), null, cancel));
        }
    }

    /// <summary>Each device writes only its own file; the dashboard adds them up.</summary>
    private async Task StatsPassAsync(CancellationToken cancel)
    {
        var store = LifetimeStatsStore.Shared;
        if (store.Current.TotalRuns > 0)
        {
            await DriveClient.WriteAsync($"stats-{_state.DeviceId}.json",
                Write(new StatsPayload(_state.DeviceId, Now(), store.ToSync())), "stats", cancel);
        }
        var others = new List<SyncStats>();
        foreach (var json in await DriveClient.ReadAllAsync("stats", cancel))
        {
            if (TryParse<StatsPayload>(json) is { Stats: not null } payload && payload.DeviceId != _state.DeviceId)
            {
                others.Add(payload.Stats);
            }
        }
        store.SetOtherDevices(others);
    }

    private async Task RunsPassAsync(CancellationToken cancel)
    {
        var runs = RunLog.Load();
        var signature = string.Join(",", runs.Select(r => r.RunId).Order());
        if (_state.Dirty.Contains("runs") || signature != _state.RunsSignature)
        {
            await PushAsync("runs", stamp => DriveClient.WriteAsync($"runs-{_state.DeviceId}.json",
                Write(new RunsPayload(_state.DeviceId, stamp, runs.Select(RunLog.ToSync).ToList())), "runs", cancel));
            _state.RunsSignature = signature;
        }
        var others = new List<SyncRun>();
        foreach (var json in await DriveClient.ReadAllAsync("runs", cancel))
        {
            if (TryParse<RunsPayload>(json) is { Runs: not null } payload && payload.DeviceId != _state.DeviceId)
            {
                others.AddRange(payload.Runs);
            }
        }
        RunLog.SetOtherDevices(others);
    }

    private static T? TryParse<T>(string json) where T : class
    {
        try
        {
            return Parse<T>(json);
        }
        catch (Exception ex) when (ex is JsonException or FormatException)
        {
            return null;
        }
    }

    // MARK: Settings

    private static readonly string[] SharedKeys =
    [
        "cleanupEnabled", "smartCleanup", "soundEnabled", "vadEnabled", "removeFillerWords",
        "learnFromCorrectionsEnabled", "muteWhileRecording", "appearance", "historyLimit", "autoDeleteInterval",
    ];

    private static JsonObject SharedSettings()
    {
        var s = Settings.Shared;
        static string Camel(string name) => char.ToLowerInvariant(name[0]) + name[1..];
        return new JsonObject
        {
            ["cleanupEnabled"] = s.CleanupEnabled,
            ["smartCleanup"] = s.SmartCleanup,
            ["soundEnabled"] = s.SoundEnabled,
            ["vadEnabled"] = s.VadEnabled,
            ["removeFillerWords"] = s.RemoveFillerWords,
            ["learnFromCorrectionsEnabled"] = s.LearnFromCorrectionsEnabled,
            ["muteWhileRecording"] = s.MuteWhileRecording,
            ["appearance"] = Camel(s.Appearance.ToString()),
            ["historyLimit"] = s.HistoryLimit,
            ["autoDeleteInterval"] = Camel(s.AutoDeleteInterval.ToString()),
        };
    }

    private static void ApplySettings(JsonObject remote)
    {
        var s = Settings.Shared;
        bool Flag(string key, bool current) => remote[key] is JsonValue v && v.TryGetValue(out bool b) ? b : current;
        s.CleanupEnabled = Flag("cleanupEnabled", s.CleanupEnabled);
        s.SmartCleanup = Flag("smartCleanup", s.SmartCleanup);
        s.SoundEnabled = Flag("soundEnabled", s.SoundEnabled);
        s.VadEnabled = Flag("vadEnabled", s.VadEnabled);
        s.RemoveFillerWords = Flag("removeFillerWords", s.RemoveFillerWords);
        s.LearnFromCorrectionsEnabled = Flag("learnFromCorrectionsEnabled", s.LearnFromCorrectionsEnabled);
        s.MuteWhileRecording = Flag("muteWhileRecording", s.MuteWhileRecording);
        if (Enum.TryParse<AppearanceMode>((string?)remote["appearance"], true, out var appearance)) s.Appearance = appearance;
        if (Enum.TryParse<AutoDeleteInterval>((string?)remote["autoDeleteInterval"], true, out var interval)) s.AutoDeleteInterval = interval;
        if (remote["historyLimit"] is JsonValue limit && limit.TryGetValue(out int count)) s.HistoryLimit = count;
        s.Save();
    }

    private async Task SettingsPassAsync(CancellationToken cancel)
    {
        var json = await DriveClient.ReadAsync("settings.json", cancel);
        // The Mac creates this file; Windows does not know everything that belongs in it.
        if (json is null || JsonNode.Parse(json) is not JsonObject file || file["settings"] is not JsonObject remote) return;
        if (!DateTime.TryParse((string?)file["updatedAt"], out var updated)) return;
        updated = updated.ToUniversalTime();

        var remoteChanged = Seen("settings") is not { } seen || !SyncDecision.IsSame(seen, updated);
        if (remoteChanged)
        {
            ApplySettings(remote);
            Agreed("settings", updated);
            _state.SharedSettings = SharedSettings().ToJsonString();
            return;
        }

        var local = SharedSettings();
        var text = local.ToJsonString();
        if (text == _state.SharedSettings) return;
        foreach (var key in SharedKeys) remote[key] = local[key]!.DeepClone();
        await PushAsync("settings", async stamp =>
        {
            file["updatedAt"] = stamp.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", System.Globalization.CultureInfo.InvariantCulture);
            file["deviceID"] = _state.DeviceId;
            await DriveClient.WriteAsync("settings.json", file.ToJsonString(), null, cancel);
        });
        _state.SharedSettings = text;
    }
}
