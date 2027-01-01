using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading.Channels;
using Shush.Core.Core;
using Shush.Core.Support;

namespace Shush.Core.Transcription;

/// <summary>
/// TinyASR. For Arabic, as in <c>TinyASREngine.swift</c>: live text while the key is held, and
/// a second, more accurate pass over the same audio that gives the text typed on release.
/// The library isn't thread safe per object, so the session and the second pass each stay on
/// one task of their own; the audio thread only queues samples.
/// </summary>
public sealed class TinyAsrEngine : ITranscriptionEngine
{
    private readonly SpeechModel _model;
    private readonly string _language;
    private readonly bool _secondPass;

    private TinyAsrEngine(SpeechModel model, string language, bool secondPass) =>
        (_model, _language, _secondPass) = (model, language, secondPass);

    /// <summary>Live text and a second pass, with the model's Egyptian setting.</summary>
    public static TinyAsrEngine Arabic() => new(SpeechModel.Arabic, "ar-EG", true);

    /// <summary>Live English words only, for <see cref="LivePreviewEngine"/>.</summary>
    public static TinyAsrEngine EnglishPreview() => new(SpeechModel.EnglishPreview, "en", false);

    public IReadOnlyList<string> BiasPhrases { get; set; } = [];
    public bool ShowsLiveText => true;

    private readonly Channel<float[]> _live = Channel.CreateUnbounded<float[]>();
    private readonly Channel<float[]> _second = Channel.CreateUnbounded<float[]>();
    private readonly Channel<TranscriptionChunk> _output = Channel.CreateUnbounded<TranscriptionChunk>();
    private volatile bool _discarded;

    private static readonly SemaphoreSlim Loading = new(1, 1);
    private static readonly Dictionary<string, nint> Loaded = [];

    public async IAsyncEnumerable<TranscriptionChunk> StartAsync(
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken cancellationToken)
    {
        _ = RunAsync();
        await foreach (var chunk in _output.Reader.ReadAllAsync(cancellationToken))
        {
            yield return chunk;
        }
    }

    private async Task RunAsync()
    {
        try
        {
            var models = await Task.Run(() => LoadModelsAsync(_model));
            var hints = string.Join(", ", BiasPhrases);
            var shown = "";
            var live = Task.Run(() => LiveAsync(models, hints, text => shown = text));
            var second = _secondPass ? Task.Run(() => SecondPassAsync(models, hints)) : Task.FromResult("");
            await Task.WhenAll(live, second);

            if (!_discarded)
            {
                // A second pass that heard nothing leaves what was shown live.
                var final = second.Result.Length > 0 ? second.Result : shown;
                _output.Writer.TryWrite(new TranscriptionChunk(TrimTrailingDots(final), true));
            }
            _output.Writer.TryComplete();
        }
        catch (Exception ex)
        {
            Log.Speech.Error("TinyASR failed", ex);
            _output.Writer.TryComplete(ex);
        }
    }

    /// <summary>Loading takes a moment, so the models are kept once loaded.</summary>
    private static async Task<nint> LoadModelsAsync(SpeechModel model)
    {
        await Loading.WaitAsync();
        try
        {
            if (Loaded.TryGetValue(model.SpeechPath, out var loaded)) return loaded;
            var error = new byte[512];
            var models = tinyasr_load_file(model.SpeechPath, model.VoiceDetectorPath, error, (nuint)error.Length);
            if (models == 0) throw new TranscriptionException(Message(error));
            // Steps wait for their slowest thread, so the physical cores only.
            tinyasr_set_threads(models, (uint)Math.Clamp(Environment.ProcessorCount / 2, 1, 8));
            return Loaded[model.SpeechPath] = models;
        }
        finally
        {
            Loading.Release();
        }
    }

    private async Task LiveAsync(nint models, string hints, Action<string> show)
    {
        var error = new byte[512];
        // Beam 4 and the light live mode, as on the Mac.
        var session = tinyasr_session_new(models, _language, 0, 4, 1, error, (nuint)error.Length);
        if (session == 0) throw new TranscriptionException(Message(error));
        try
        {
            if (hints.Length > 0) tinyasr_session_set_context(session, hints, null, null, 0);
            var transcript = new LiveTranscript();
            await foreach (var samples in _live.Reader.ReadAllAsync())
            {
                if (_discarded) continue;
                var events = Marshal.PtrToStringUTF8(tinyasr_session_push(session, samples, (nuint)samples.Length));
                if (events is null || !transcript.Apply(events)) continue;
                show(transcript.Text);
                _output.Writer.TryWrite(new TranscriptionChunk(transcript.Text, false));
            }
        }
        finally
        {
            tinyasr_session_free(session);
        }
    }

    private async Task<string> SecondPassAsync(nint models, string hints)
    {
        var error = new byte[512];
        var file = tinyasr_file_new(models, _language, 4, error, (nuint)error.Length);
        if (file == 0)
        {
            Log.Speech.Error($"TinyASR second pass failed: {Message(error)}");
            return "";
        }
        try
        {
            if (hints.Length > 0) tinyasr_file_set_context(file, hints, null, null, 0);
            var words = new List<string>();
            await foreach (var samples in _second.Reader.ReadAllAsync())
            {
                if (_discarded) continue;
                tinyasr_file_push(file, samples, (nuint)samples.Length);
                Drain(file, words);
            }
            if (_discarded) return "";
            tinyasr_file_finish(file);
            Drain(file, words);
            return string.Join(" ", words);
        }
        finally
        {
            tinyasr_file_free(file);
        }
    }

    private static void Drain(nint file, List<string> words)
    {
        nint piece;
        while ((piece = tinyasr_file_next(file)) != 0)
        {
            using var json = JsonDocument.Parse(Marshal.PtrToStringUTF8(piece)!);
            words.AddRange(Words(json.RootElement));
        }
    }

    private static IEnumerable<string> Words(JsonElement array) =>
        array.EnumerateArray().Select(word => word.GetProperty("text").GetString() ?? "").ToList();

    /// <summary>The words of a live session, built from the events it returns.</summary>
    private sealed class LiveTranscript
    {
        private List<string> _committed = [];
        private List<string> _open = [];

        public string Text => string.Join(" ", _committed.Concat(_open));

        /// <returns>Whether the text changed.</returns>
        public bool Apply(string events)
        {
            var before = Text;
            using var json = JsonDocument.Parse(events);
            foreach (var entry in json.RootElement.EnumerateArray())
            {
                switch (entry.GetProperty("type").GetString())
                {
                    case "commit":
                        _committed.AddRange(Words(entry.GetProperty("words")));
                        break;
                    case "replace":
                        _committed = Words(entry.GetProperty("words")).ToList();
                        _open = [];
                        break;
                    case "partial":
                        _open = Words(entry.GetProperty("open")).Concat(Words(entry.GetProperty("tail"))).ToList();
                        break;
                }
            }
            return Text != before;
        }
    }

    /// <summary>The model ends a sentence it takes to be unfinished with dots, which nobody dictated.</summary>
    private static string TrimTrailingDots(string text)
    {
        var result = text.Trim();
        while (result.EndsWith("...") || result.EndsWith('…'))
        {
            result = result[..^(result.EndsWith('…') ? 1 : 3)].TrimEnd();
        }
        return result;
    }

    public ValueTask FeedAsync(AudioChunk chunk)
    {
        var samples = new float[chunk.Pcm16.Length / 2];
        for (var i = 0; i < samples.Length; i++) samples[i] = BitConverter.ToInt16(chunk.Pcm16, i * 2) / 32768f;
        if (samples.Length > 0)
        {
            _live.Writer.TryWrite(samples);
            if (_secondPass) _second.Writer.TryWrite(samples);
        }
        return ValueTask.CompletedTask;
    }

    public ValueTask FinishAsync()
    {
        _live.Writer.TryComplete();
        _second.Writer.TryComplete();
        return ValueTask.CompletedTask;
    }

    /// <summary>Ends without the second pass, whose text nobody would read.</summary>
    public ValueTask DisposeAsync()
    {
        _discarded = true;
        return FinishAsync();
    }

    private static string Message(byte[] error) => Encoding.UTF8.GetString(error).TrimEnd('\0');

    private const string Library = "tinyasr";

    [DllImport(Library)]
    private static extern nint tinyasr_load_file([MarshalAs(UnmanagedType.LPUTF8Str)] string asr,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string vad, byte[] err, nuint errLen);
    [DllImport(Library)] private static extern void tinyasr_set_threads(nint models, uint threads);
    [DllImport(Library)]
    private static extern nint tinyasr_session_new(nint models, [MarshalAs(UnmanagedType.LPUTF8Str)] string lang,
        nint clock, uint beam, int lowCpu, byte[] err, nuint errLen);
    [DllImport(Library)] private static extern nint tinyasr_session_push(nint session, float[] pcm, nuint n);
    [DllImport(Library)]
    private static extern void tinyasr_session_set_context(nint session, [MarshalAs(UnmanagedType.LPUTF8Str)] string? title,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string? description, [MarshalAs(UnmanagedType.LPUTF8Str)] string? caption, float score);
    [DllImport(Library)] private static extern void tinyasr_session_free(nint session);
    [DllImport(Library)]
    private static extern nint tinyasr_file_new(nint models, [MarshalAs(UnmanagedType.LPUTF8Str)] string lang,
        uint beam, byte[] err, nuint errLen);
    [DllImport(Library)]
    private static extern void tinyasr_file_set_context(nint file, [MarshalAs(UnmanagedType.LPUTF8Str)] string? title,
        [MarshalAs(UnmanagedType.LPUTF8Str)] string? description, [MarshalAs(UnmanagedType.LPUTF8Str)] string? caption, float score);
    [DllImport(Library)] private static extern void tinyasr_file_push(nint file, float[] pcm, nuint n);
    [DllImport(Library)] private static extern void tinyasr_file_finish(nint file);
    [DllImport(Library)] private static extern nint tinyasr_file_next(nint file);
    [DllImport(Library)] private static extern void tinyasr_file_free(nint file);
}
