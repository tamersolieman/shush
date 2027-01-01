using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using Shush.Core.Core;

namespace Shush.Core.Support;

public enum AppearanceMode { System, Light, Dark }

public enum AutoDeleteInterval { Never, OneDay, ThreeDays, SevenDays, ThirtyDays }

public static class AutoDeleteIntervalExtensions
{
    /// <summary>Entries older than this are purged. Null means keep everything.</summary>
    public static TimeSpan? MaxAge(this AutoDeleteInterval interval) => interval switch
    {
        AutoDeleteInterval.Never => null,
        AutoDeleteInterval.OneDay => TimeSpan.FromDays(1),
        AutoDeleteInterval.ThreeDays => TimeSpan.FromDays(3),
        AutoDeleteInterval.SevenDays => TimeSpan.FromDays(7),
        AutoDeleteInterval.ThirtyDays => TimeSpan.FromDays(30),
        _ => null,
    };
}

/// <summary>Which speech engine transcribes an utterance — see <c>ITranscriptionEngine</c>.</summary>
public enum SpeechEngineChoice { Whisper, WindowsSpeech }

public static class SpeechEngineChoiceExtensions
{
    public static bool ShowsLiveText(this SpeechEngineChoice choice) => choice == SpeechEngineChoice.WindowsSpeech;
}

/// <summary>
/// All persisted preferences, mirroring <c>Settings.swift</c>. Persisted as one JSON file
/// under <c>%LOCALAPPDATA%\Shush\settings.json</c> rather than the registry — same "plain
/// file, no server" philosophy the Mac side uses for <c>RunLog</c>, and trivially portable if
/// sync (Phase 6) needs to diff/merge it later.
/// </summary>
public sealed class Settings
{
    private static readonly Lazy<Settings> LazyShared = new(Load);
    public static Settings Shared => LazyShared.Value;

    public PushToTalkKey PushToTalkKey { get; set; } = PushToTalkKey.Default;

    /// <summary>On: hold to record, release to stop. Off: press to start, press again to stop.</summary>
    public bool PushToTalkEnabled { get; set; } = true;

    public SpeechEngineChoice Engine { get; set; } = SpeechEngineChoice.Whisper;

    /// <summary>Whisper's larger "Small" model (about 470 MB) instead of "Base".</summary>
    public bool AccurateModel { get; set; }

    /// <summary>The language last dictated in, which the next recording starts in when there is
    /// no Arabic keyboard to follow.</summary>
    public bool ArabicDictation { get; set; }

    public bool CleanupEnabled { get; set; } = true;

    /// <summary>Cleanup by the online model, when a key is saved.</summary>
    public bool SmartCleanup { get; set; }
    public bool PolishWriting { get; set; }
    public bool CheckWhenItFits { get; set; } = true;

    public OnlineProvider OnlineProvider { get; set; } = OnlineProvider.Gemini;
    public string OnlineUrl { get; set; } = OnlineModel.DefaultUrl(OnlineProvider.Gemini);
    public string OnlineModelName { get; set; } = OnlineModel.DefaultModel(OnlineProvider.Gemini);

    /// <summary>Ctrl + Alt + R rewrites the selected text.</summary>
    public bool RewriteShortcut { get; set; } = true;

    public bool ArabicInterface { get; set; }
    public bool CheckForUpdates { get; set; } = true;
    public string? GoogleAccountEmail { get; set; }
    public bool SyncEnabled { get; set; }
    public string LastRunVersion { get; set; } = "";
    public bool SoundEnabled { get; set; } = true;
    public bool VadEnabled { get; set; } = true;
    public bool RemoveFillerWords { get; set; } = true;
    public bool LearnFromCorrectionsEnabled { get; set; }

    /// <summary>A BCP-47 identifier, or "auto" for the system's current locale.</summary>
    public string SpeechLanguage { get; set; } = "auto";

    public bool TranslateToEnglish { get; set; }

    /// <summary>WASAPI endpoint id of the chosen input, or null for the system default.</summary>
    public string? MicrophoneDeviceId { get; set; }

    public bool MuteWhileRecording { get; set; }
    public AppearanceMode Appearance { get; set; } = AppearanceMode.System;
    public int HistoryLimit { get; set; } = 10;
    public AutoDeleteInterval AutoDeleteInterval { get; set; } = AutoDeleteInterval.ThreeDays;
    public bool ShowWhatsNew { get; set; } = true;

    private static string FilePath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "settings.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    private static Settings Load()
    {
        try
        {
            var json = File.ReadAllText(FilePath);
            return JsonSerializer.Deserialize<Settings>(json, JsonOptions) ?? new Settings();
        }
        catch
        {
            return new Settings();
        }
    }

    /// <summary>
    /// Fires after every <see cref="Save"/> — same live-update convention as
    /// <c>DictionaryStore.Changed</c>. Lets a window re-run its own appearance/theme logic
    /// (or anything else settings-dependent) without needing a restart. Always raised from
    /// whatever thread called Save (today, always the UI thread — every Save() call site is a
    /// XAML control's change handler) — subscribers touching XAML should still marshal via
    /// DispatcherQueue.TryEnqueue rather than assume that, the same way DictionaryStore.Changed
    /// subscribers do.
    /// </summary>
    public static event Action? Changed;

    private static readonly object SaveGate = new();

    public void Save()
    {
        // Sync saves from its own thread. Written beside and moved over, so a crash half way
        // can't leave a file that reads as "no settings".
        lock (SaveGate)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
                File.WriteAllText(FilePath + ".new", JsonSerializer.Serialize(this, JsonOptions));
                File.Move(FilePath + ".new", FilePath, overwrite: true);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                Log.App.Error("Couldn't save settings", ex);
            }
        }
        Changed?.Invoke();
    }
}
