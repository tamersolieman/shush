using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shush.Dictionary;

/// <summary>
/// The files in the Google Drive app folder, shared with the Mac app: same names, same keys,
/// same dates. See <c>SyncPayloads.swift</c>.
/// </summary>
public static class SyncJson
{
    public static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        Converters = { new SwiftDateConverter() },
    };

    /// <summary>Swift's ISO 8601 dates have whole seconds and reject anything finer.</summary>
    private sealed class SwiftDateConverter : JsonConverter<DateTime>
    {
        public override DateTime Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions options) =>
            DateTime.Parse(reader.GetString()!, CultureInfo.InvariantCulture,
                DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal);

        public override void Write(Utf8JsonWriter writer, DateTime value, JsonSerializerOptions options) =>
            writer.WriteStringValue(value.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture));
    }
}

public sealed record DictionaryPayload(
    DateTime UpdatedAt, [property: JsonPropertyName("deviceID")] string DeviceId, string FileText);

public sealed record SnippetsPayload(
    DateTime UpdatedAt, [property: JsonPropertyName("deviceID")] string DeviceId, List<Snippet> Snippets);

public sealed record SyncRun(
    Guid Id, DateTime Date, string Engine, double AudioSeconds, double ProcessSeconds, string Text,
    List<AppliedCorrection>? Corrections = null, string? AppName = null,
    [property: JsonPropertyName("appBundleID")] string? AppBundleId = null);

public sealed record RunsPayload(
    [property: JsonPropertyName("deviceID")] string DeviceId, DateTime UpdatedAt, List<SyncRun> Runs);

public sealed record SyncAppTally(
    string Name, int Count, [property: JsonPropertyName("bundleID")] string? BundleId = null);

public sealed record SyncStats(
    int TotalRuns, int TotalWords, double TotalAudioSeconds, int DictionaryFixes, int WordsCorrected,
    Dictionary<string, SyncAppTally> AppTallies, Dictionary<string, int> DayCounts, Dictionary<string, int> MonthWords);

public sealed record StatsPayload(
    [property: JsonPropertyName("deviceID")] string DeviceId, DateTime UpdatedAt, SyncStats Stats);

public enum SyncAction { None, Pull, Push, Merge }

/// <summary>Which way one synced item has to move. See <c>SyncDecision.swift</c>.</summary>
public static class SyncDecision
{
    public static SyncAction Decide(DateTime? remote, DateTime? lastSeen, bool dirty, bool hasLocal)
    {
        if (remote is not { } stamp) return dirty || hasLocal ? SyncAction.Push : SyncAction.None;

        var remoteChanged = lastSeen is not { } seen || !IsSame(seen, stamp);
        var localChanged = dirty || (lastSeen is null && hasLocal);
        return (remoteChanged, localChanged) switch
        {
            (true, true) => SyncAction.Merge,
            (true, false) => SyncAction.Pull,
            (false, true) => SyncAction.Push,
            _ => SyncAction.None,
        };
    }

    /// <summary>Drive keeps whole seconds, so compare at that precision.</summary>
    public static bool IsSame(DateTime a, DateTime b) =>
        a.ToUniversalTime().Ticks / TimeSpan.TicksPerSecond == b.ToUniversalTime().Ticks / TimeSpan.TicksPerSecond;
}
