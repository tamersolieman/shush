using System.Runtime.InteropServices;
using Shush.Core.Support;
using Shush.Core.Transcription;
using Shush.Dictionary;

namespace Shush.Core.Core;

/// <summary>
/// The dictation state machine — mirrors <c>DictationController.swift</c>: hold key → record →
/// release → transcribe → dictionary-correct → inject.
/// </summary>
public sealed class DictationController : IDisposable
{
    public enum DictationState { Idle, Starting, Listening, Finishing, Error }

    public DictationState State { get; private set; } = DictationState.Idle;
    public string Transcript { get; private set; } = "";
    public float Level { get; private set; }

    /// <summary>
    /// The message for the most recent <see cref="DictationState.Error"/>, valid while
    /// <see cref="State"/> is <c>Error</c>. The Swift original's <c>DictationState.error(String)</c>
    /// carries its message as an associated enum value; this C# port's <see cref="DictationState"/>
    /// is a plain enum, so <see cref="Fail"/> stashes the message here instead for UI surfaces
    /// (the HUD) that need to display it.
    /// </summary>
    public string? ErrorMessage { get; private set; }

    public event Action? StateChanged;

    /// <summary>Text was just typed into another app. Raised on the UI thread.</summary>
    public event Action<string>? Typed;
    /// <summary>"When it fits" changed words: the changes, what was typed, and the text without them.</summary>
    public event Action<IReadOnlyList<FitChange>, string, string>? FitsApplied;
    /// <summary>The rewrite shortcut was pressed.</summary>
    public event Action? RewriteRequested;
    /// <summary>Escape was pressed anywhere.</summary>
    public event Action? Escaped;

    public bool IsArabic { get; private set; }
    /// <summary>How much of the Arabic model has arrived, as a percentage, while it is downloading.</summary>
    public int? ArabicDownload { get; private set; }

    private readonly HotkeyMonitor _hotkey = new();
    private readonly AudioCapture _capture = new();
    private readonly Func<bool, ITranscriptionEngine> _makeEngine;
    private readonly object _audioGate = new();
    /// <summary>The recording so far, replayed to the other engine when the language changes.</summary>
    private readonly List<AudioChunk> _heard = [];
    private bool? _keyboard;
    private readonly Func<DictionaryCorrector> _makeCorrector;

    private ITranscriptionEngine? _engine;
    private CancellationTokenSource? _sessionCts;
    private Task<string>? _consumeTask;
    private DateTime? _holdStarted;
    private bool _mutedForRecording;
    /// <summary>Counts recordings, so work left over from a cancelled one is dropped.</summary>
    private int _session;

    public DictationController(Func<bool, ITranscriptionEngine> makeEngine, Func<DictionaryCorrector> makeCorrector)
    {
        _makeEngine = makeEngine;
        _makeCorrector = makeCorrector;
    }

    public bool Activate()
    {
        _hotkey.Key = Settings.Shared.PushToTalkKey;
        _hotkey.OnPress = () =>
        {
            Log.Hotkey.Info($"Key pressed while {State}");
            if (Settings.Shared.PushToTalkEnabled)
            {
                BeginDictation();
            }
            else if (IsActive(State))
            {
                EndDictation();
            }
            else
            {
                BeginDictation();
            }
        };
        _hotkey.OnRelease = () =>
        {
            if (Settings.Shared.PushToTalkEnabled) EndDictation();
        };
        _hotkey.TakesSpace = () => Settings.Shared.PushToTalkEnabled
            && State is DictationState.Starting or DictationState.Listening;
        _hotkey.OnSpace = ToggleLanguage;
        _hotkey.OnEscape = () =>
        {
            if (IsActive(State)) CancelDictation();
            Escaped?.Invoke();
        };
        _hotkey.TakesRewrite = () => Settings.Shared.RewriteShortcut && State == DictationState.Idle;
        _hotkey.OnRewrite = () => RewriteRequested?.Invoke();
        var started = _hotkey.Start();
        if (started) Log.Hotkey.Info($"Activated with key={Settings.Shared.PushToTalkKey.DisplayName}");
        else Log.Hotkey.Error($"Failed to register hook for key={Settings.Shared.PushToTalkKey.DisplayName}");
        return started;
    }

    public void Deactivate()
    {
        _hotkey.Stop();
        CancelDictation();
    }

    public bool ReloadHotkey()
    {
        _hotkey.Stop();
        return Activate();
    }

    /// <summary>
    /// Manual-trigger counterparts to the hotkey-driven <see cref="BeginDictation"/> /
    /// <see cref="EndDictation"/> / <see cref="CancelDictation"/> — thin public wrappers with
    /// the same guard behavior, for UI affordances (the Transcripts page's Record button, the
    /// HUD's cancel button) that don't go through <see cref="HotkeyMonitor"/> at all. Mirrors
    /// <c>DictationController.swift</c>'s <c>startButtonRecording()</c> / <c>stopButtonRecording()</c>
    /// (<c>MainWindow.swift</c>) and <c>cancelCurrentRecording()</c> (<c>HUDView.swift</c>).
    /// </summary>
    public void StartButtonRecording() => BeginDictation();

    public void StopButtonRecording() => EndDictation();

    public void CancelCurrentRecording() => CancelDictation();

    public static bool IsActive(DictationState state) =>
        state is DictationState.Starting or DictationState.Listening or DictationState.Finishing;

    private void SetState(DictationState state)
    {
        State = state;
        StateChanged?.Invoke();
    }

    private async void BeginDictation()
    {
        if (State != DictationState.Idle) return;
        _session++;
        Log.App.Info($"Dictation starting (engine={Settings.Shared.Engine})");
        PickLanguage();
        SetState(DictationState.Starting);
        Transcript = "";
        _holdStarted = DateTime.UtcNow;

        if (Settings.Shared.MuteWhileRecording)
        {
            _mutedForRecording = SystemAudio.SetOutputMuted(true);
        }

        try
        {
            lock (_audioGate)
            {
                _heard.Clear();
                StartEngine();
            }

            _capture.Start(
                Settings.Shared.MicrophoneDeviceId,
                // TinyASR finds the pauses itself, and needs to hear them.
                Settings.Shared.VadEnabled && !IsArabic,
                Settings.Shared.Engine.ShowsLiveText() ? 0.8 : 0.35,
                onBuffer: chunk =>
                {
                    lock (_audioGate)
                    {
                        _heard.Add(chunk);
                        _ = _engine?.FeedAsync(chunk);
                    }
                },
                onLevel: level => Level += (level - Level) * 0.35f);

            if (State != DictationState.Starting)
            {
                await Teardown();
                return;
            }

            SetState(DictationState.Listening);
            if (Settings.Shared.SoundEnabled) SystemSound.Tick();
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Failed to start transcription engine", ex);
            Fail(ex.Message);
        }
    }

    /// <summary>Starts the engine for the current language and gives it what has been heard.</summary>
    private void StartEngine()
    {
        _engine = _makeEngine(IsArabic);
        _engine.BiasPhrases = DictionaryBiasing.BiasPhrases(DictionaryStore.Shared.Entries);
        _sessionCts = new CancellationTokenSource();
        _consumeTask = ConsumeAsync(_engine.StartAsync(_sessionCts.Token), _sessionCts.Token);
        foreach (var chunk in _heard) _ = _engine.FeedAsync(chunk);
    }

    /// <summary>
    /// The keyboard decides; without an Arabic keyboard, the last language used does. Arabic
    /// waits for its model, and English carries on while that arrives.
    /// </summary>
    private void PickLanguage()
    {
        _keyboard = KeyboardLanguage.CurrentIsArabic();
        Log.Hotkey.Info($"Keyboard at start: {KeyboardLanguage.Describe()}");
        IsArabic = _keyboard ?? Settings.Shared.ArabicDictation;
        if (IsArabic && !SpeechModel.Arabic.IsInstalled)
        {
            IsArabic = false;
            _ = DownloadArabicAsync();
        }
    }

    /// <summary>Switches between English and Arabic during a recording: the pill's button, or
    /// Space while the key is held. The keyboard moves with it.</summary>
    public void ToggleLanguage()
    {
        if (Use(!IsArabic)) _keyboard = IsArabic;
        else return;
        KeyboardLanguage.Select(IsArabic);
    }

    /// <summary>Called while recording: a change of keyboard language changes the recording too.</summary>
    public void FollowKeyboard()
    {
        var now = KeyboardLanguage.CurrentIsArabic();
        if (now == _keyboard) return;
        Log.Hotkey.Info($"Keyboard changed: {KeyboardLanguage.Describe()}");
        _keyboard = now;
        if (now is bool arabic && arabic != IsArabic) Use(arabic);
    }

    private bool Use(bool arabic)
    {
        if (State is not (DictationState.Starting or DictationState.Listening)) return false;
        if (arabic && !SpeechModel.Arabic.IsInstalled)
        {
            _ = DownloadArabicAsync();
            return false;
        }

        lock (_audioGate)
        {
            _sessionCts?.Cancel();
            if (_engine is not null) _ = _engine.DisposeAsync();
            IsArabic = arabic;
            Transcript = "";
            StartEngine();
        }
        Settings.Shared.ArabicDictation = arabic;
        Settings.Shared.Save();
        return true;
    }

    private async Task DownloadArabicAsync()
    {
        if (ArabicDownload is not null) return;
        ArabicDownload = 0;
        try
        {
            await Task.Run(() => SpeechModel.Arabic.InstallAsync(percent => ArabicDownload = percent));
            Log.Speech.Info("Arabic model installed");
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Arabic model download failed", ex);
            if (State == DictationState.Idle) Fail("Couldn’t get the Arabic model. Check your connection and try again.");
        }
        finally
        {
            ArabicDownload = null;
        }
    }

    private async Task<string> ConsumeAsync(IAsyncEnumerable<TranscriptionChunk> chunks, CancellationToken session)
    {
        var latest = "";
        try
        {
            await foreach (var chunk in chunks)
            {
                if (session.IsCancellationRequested) break;
                latest = chunk.Text;
                Transcript = latest;
            }
        }
        catch (OperationCanceledException)
        {
            // Cancelled, or replaced by the other language's engine.
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Transcription stream failed", ex);
            Fail(ex.Message);
        }
        return latest;
    }

    private async void EndDictation()
    {
        if (!IsActive(State) || State == DictationState.Finishing) return;
        var session = _session;
        bool Stale() => session != _session || State != DictationState.Finishing;
        SetState(DictationState.Finishing);
        _capture.Stop();
        Level = 0;
        var releasedAt = DateTime.UtcNow;
        UnmuteIfNeeded();

        try
        {
            var finishTask = FinishAndCollect();
            var timeoutTask = Task.Delay(TimeSpan.FromSeconds(30));
            var completed = await Task.WhenAny(finishTask, timeoutTask);

            if (completed != finishTask)
            {
                if (Stale()) return;
                Log.Speech.Error("Transcription timed out after 30s");
                Fail("Transcription took too long and was cancelled.");
                return;
            }

            var raw = await finishTask;
            if (Stale()) return; // failed or cancelled meanwhile
            if (string.IsNullOrWhiteSpace(raw))
            {
                Log.App.Info("Dictation produced no text (silence/VAD) - nothing recorded or injected");
                SetState(DictationState.Idle);
                Transcript = "";
                return;
            }

            var processed = await ProcessAsync(raw);
            if (Stale()) return; // cancelled during cleanup
            var (output, corrections) = (processed.Text, processed.Corrections);
            Log.App.Info($"Dictation finished: {output.Length} chars, {corrections.Count} correction(s) applied");

            var (appName, appBundleId) = CaptureForegroundApp();
            try
            {
                RunLog.Record(new DictationRun(
                    Date: releasedAt,
                    Engine: IsArabic ? "TinyASR (Arabic)" : Settings.Shared.Engine.ToString(),
                    AudioSeconds: _holdStarted is null ? 0 : (releasedAt - _holdStarted.Value).TotalSeconds,
                    ProcessSeconds: (DateTime.UtcNow - releasedAt).TotalSeconds,
                    Text: output,
                    Corrections: corrections.Count > 0 ? corrections : null,
                    AppName: appName,
                    AppBundleId: appBundleId));
            }
            catch (Exception ex)
            {
                // Recording history/stats must never cost the user the text they just dictated -
                // log and continue to injection rather than letting this (async void) throw,
                // which would crash the whole app and wedge State at Finishing forever.
                Log.App.Error("Failed to record run to history/lifetime stats", ex);
            }

            var paste = TextInjector.InsertAsync(output);
            if (Settings.Shared.SoundEnabled) SystemSound.Pop();
            SetState(DictationState.Idle);
            Transcript = "";
            await paste;

            if (!processed.IsSnippet) Typed?.Invoke(output);
            if (processed.Fits.Count > 0 && DictionaryCorrector.Reverting(processed.Fits, output) is { } original)
            {
                FitsApplied?.Invoke(processed.Fits, output, original);
            }
        }
        catch (Exception ex)
        {
            // This is async void: anything thrown here would close the app.
            Log.App.Error("Finishing a dictation failed", ex);
            if (!Stale()) Fail("Something went wrong while typing the text.");
        }
        finally
        {
            if (session == _session) _holdStarted = null;
        }
    }

    private sealed record Processed(
        string Text, IReadOnlyList<AppliedCorrection> Corrections, IReadOnlyList<FitChange> Fits, bool IsSnippet);

    /// <summary>
    /// What happens to the words between hearing and typing. Mirrors the same stretch of
    /// <c>DictationController.swift</c>.
    /// </summary>
    private async Task<Processed> ProcessAsync(string raw)
    {
        var settings = Settings.Shared;
        // A snippet cue is matched on the raw transcript and its text typed verbatim: cleanup
        // and the dictionary would rewrite a link or a signature.
        if (SnippetStore.Shared.Match(raw) is { } snippet) return new(snippet.Text, [], [], true);

        var corrector = _makeCorrector();
        var (heard, early) = corrector.Apply(raw);
        if (IsArabic)
        {
            // Cleanup and "When it fits" are written for English.
            if (settings.CleanupEnabled) heard = SelfCorrector.Apply(heard).Text;
            return new(heard, early, [], false);
        }

        var cleaned = heard;
        IReadOnlyList<string> terms = DictionaryBiasing.BiasPhrases(DictionaryStore.Shared.Entries);
        if (settings.CleanupEnabled) cleaned = SelfCorrector.Apply(cleaned, terms).Text;
        IReadOnlyList<FitChange> fits = [];
        if (settings.CheckWhenItFits) (cleaned, fits) = await OnlineModel.FitAsync(corrector, cleaned);
        if (settings.CleanupEnabled)
        {
            var smart = settings.SmartCleanup ? await OnlineModel.CleanupAsync(cleaned, terms) : null;
            cleaned = smart ?? RuleBasedCleanup.Format(cleaned, settings.RemoveFillerWords);
        }
        // And again after cleanup, for anything it brought together.
        var late = corrector.Apply(cleaned, early.Select(c => c.To).ToHashSet());
        var applied = early
            .Concat(fits.Select(f => new AppliedCorrection(f.Heard, f.Write, 1)))
            .Concat(late.Applied)
            .ToList();
        return new(late.Text, applied, fits, false);
    }

    private async Task<string> FinishAndCollect()
    {
        if (_engine is not null) await _engine.FinishAsync();
        var text = _consumeTask is null ? "" : await _consumeTask;
        return text;
    }

    private void CancelDictation()
    {
        _capture.Stop();
        UnmuteIfNeeded();
        _sessionCts?.Cancel();
        var engine = _engine;
        _engine = null;
        if (engine is not null) _ = engine.DisposeAsync();

        SetState(DictationState.Idle);
        Transcript = "";
        Level = 0;
    }

    private async Task Teardown()
    {
        _capture.Stop();
        if (_engine is not null) await _engine.DisposeAsync();
        SetState(DictationState.Idle);
    }

    private void UnmuteIfNeeded()
    {
        if (!_mutedForRecording) return;
        SystemAudio.SetOutputMuted(false);
        _mutedForRecording = false;
    }

    private void Fail(string message)
    {
        Log.App.Error($"Dictation failed: {message}");
        _capture.Stop();
        _sessionCts?.Cancel();
        var engine = _engine;
        _engine = null;
        if (engine is not null) _ = engine.DisposeAsync();
        UnmuteIfNeeded();
        ErrorMessage = message;
        SetState(DictationState.Error);
        Level = 0;

        _ = Task.Run(async () =>
        {
            await Task.Delay(TimeSpan.FromSeconds(3));
            if (State == DictationState.Error) SetState(DictationState.Idle);
        });
    }

    public void Dispose()
    {
        Deactivate();
        _hotkey.Dispose();
        _capture.Dispose();
    }

    // MARK: - Foreground app capture

    [DllImport("user32.dll")]
    private static extern nint GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(nint hWnd, out uint processId);

    /// <summary>
    /// Captures the app that's about to receive the text — mirrors
    /// <c>DictationController.swift</c>'s <c>NSWorkspace.shared.frontmostApplication</c> read
    /// right before recording the run, via <c>GetForegroundWindow</c> +
    /// <c>GetWindowThreadProcessId</c> instead. There's no bundle-id equivalent on Windows, so
    /// the owning executable's path stands in for it; <see cref="System.Diagnostics.Process.MainModule"/>
    /// can throw for elevated/protected processes (access denied), in which case this falls
    /// back to the process name for both fields rather than losing app tracking for the whole
    /// run.
    /// </summary>
    private static (string? AppName, string? AppBundleId) CaptureForegroundApp()
    {
        try
        {
            var hwnd = GetForegroundWindow();
            if (hwnd == nint.Zero) return (null, null);

            GetWindowThreadProcessId(hwnd, out var pid);
            if (pid == 0) return (null, null);

            using var process = System.Diagnostics.Process.GetProcessById((int)pid);
            var name = process.ProcessName;
            try
            {
                var path = process.MainModule?.FileName;
                return (name, path ?? name);
            }
            catch (Exception ex)
            {
                // Expected for elevated/protected processes (access denied on MainModule) -
                // logged at Info rather than Error since falling back to the process name alone
                // is a fine, common outcome, not a real problem.
                Log.App.Info($"Foreground app capture: MainModule inaccessible for '{name}' ({ex.GetType().Name}), using process name only");
                return (name, name);
            }
        }
        catch (Exception ex)
        {
            Log.App.Info($"Foreground app capture failed: {ex.GetType().Name}: {ex.Message}");
            return (null, null);
        }
    }
}
