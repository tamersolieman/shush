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

    private readonly HotkeyMonitor _hotkey = new();
    private readonly AudioCapture _capture = new();
    private readonly Func<ITranscriptionEngine> _makeEngine;
    private readonly Func<DictionaryCorrector> _makeCorrector;

    private ITranscriptionEngine? _engine;
    private CancellationTokenSource? _sessionCts;
    private Task<string>? _consumeTask;
    private DateTime? _holdStarted;
    private bool _mutedForRecording;

    public DictationController(Func<ITranscriptionEngine> makeEngine, Func<DictionaryCorrector> makeCorrector)
    {
        _makeEngine = makeEngine;
        _makeCorrector = makeCorrector;
    }

    public bool Activate()
    {
        _hotkey.Key = Settings.Shared.PushToTalkKey;
        _hotkey.OnPress = () =>
        {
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
        return _hotkey.Start();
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

    private static bool IsActive(DictationState state) =>
        state is DictationState.Starting or DictationState.Listening or DictationState.Finishing;

    private void SetState(DictationState state)
    {
        State = state;
        StateChanged?.Invoke();
    }

    private async void BeginDictation()
    {
        if (State != DictationState.Idle) return;
        SetState(DictationState.Starting);
        Transcript = "";
        _holdStarted = DateTime.UtcNow;

        if (Settings.Shared.MuteWhileRecording)
        {
            _mutedForRecording = SystemAudio.SetOutputMuted(true);
        }

        try
        {
            _engine = _makeEngine();
            _engine.BiasPhrases = DictionaryBiasing.BiasPhrases(DictionaryStore.Shared.Entries);
            _sessionCts = new CancellationTokenSource();

            var chunks = _engine.StartAsync(_sessionCts.Token);

            _capture.Start(
                Settings.Shared.MicrophoneDeviceId,
                Settings.Shared.VadEnabled,
                Settings.Shared.Engine.ShowsLiveText() ? 0.8 : 0.35,
                onBuffer: chunk => _ = _engine!.FeedAsync(chunk),
                onLevel: level => Level += (level - Level) * 0.35f);

            if (State != DictationState.Starting)
            {
                await Teardown();
                return;
            }

            SetState(DictationState.Listening);
            if (Settings.Shared.SoundEnabled) SystemSound.Tick();

            _consumeTask = ConsumeAsync(chunks);
        }
        catch (Exception ex)
        {
            Fail(ex.Message);
        }
    }

    private async Task<string> ConsumeAsync(IAsyncEnumerable<TranscriptionChunk> chunks)
    {
        var latest = "";
        try
        {
            await foreach (var chunk in chunks)
            {
                latest = chunk.Text;
                Transcript = latest;
            }
        }
        catch (Exception ex)
        {
            Fail(ex.Message);
        }
        return latest;
    }

    private async void EndDictation()
    {
        if (!IsActive(State) || State == DictationState.Finishing) return;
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
                Fail("Transcription took too long and was cancelled.");
                return;
            }

            var raw = await finishTask;
            if (string.IsNullOrWhiteSpace(raw))
            {
                SetState(DictationState.Idle);
                Transcript = "";
                return;
            }

            var corrector = _makeCorrector();
            var (output, corrections) = corrector.Apply(raw);

            var (appName, appBundleId) = CaptureForegroundApp();
            RunLog.Record(new DictationRun(
                Date: releasedAt,
                Engine: Settings.Shared.Engine.ToString(),
                AudioSeconds: _holdStarted is null ? 0 : (releasedAt - _holdStarted.Value).TotalSeconds,
                ProcessSeconds: (DateTime.UtcNow - releasedAt).TotalSeconds,
                Text: output,
                Corrections: corrections.Count > 0 ? corrections : null,
                AppName: appName,
                AppBundleId: appBundleId));

            TextInjector.Insert(output);
            if (Settings.Shared.SoundEnabled) SystemSound.Pop();

            SetState(DictationState.Idle);
            Transcript = "";
        }
        finally
        {
            _holdStarted = null;
        }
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
        if (_engine is not null) await _engine.FinishAsync();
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
        _capture.Stop();
        _sessionCts?.Cancel();
        _engine = null;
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
            catch
            {
                return (name, name);
            }
        }
        catch
        {
            return (null, null);
        }
    }
}
