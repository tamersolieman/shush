using System.IO;
using System.Threading.Channels;
using Shush.Core.Core;
using Shush.Core.Support;
using Whisper.net;
using Whisper.net.Ggml;

namespace Shush.Core.Transcription;

/// <summary>
/// On-device batch transcription via whisper.cpp (through the <c>Whisper.net</c> binding).
/// Resolves once on <see cref="FinishAsync"/> — like Parakeet/Cohere on the Mac side, not
/// like Apple's streaming engine — since whisper.cpp's own streaming mode is markedly less
/// accurate than a single full-context pass over the whole utterance.
///
/// Model file lives under <c>%LOCALAPPDATA%\Shush\Models\</c>, downloaded on first use of a
/// given size via <see cref="EnsureModelAsync"/> — mirrors the Mac Parakeet/Cohere engines'
/// own "~470 MB model" download-on-first-use behavior.
/// </summary>
public sealed class WhisperEngine(GgmlType modelSize = GgmlType.Base) : ITranscriptionEngine
{
    public IReadOnlyList<string> BiasPhrases { get; set; } = [];
    public bool ShowsLiveText => false;

    private WhisperFactory? _factory;
    private WhisperProcessor? _processor;
    private readonly List<byte> _pcmBuffer = [];
    private Channel<TranscriptionChunk>? _channel;

    public static string ModelDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "Models");

    public static async Task<string> EnsureModelAsync(GgmlType modelSize, CancellationToken cancellationToken = default)
    {
        Directory.CreateDirectory(ModelDirectory);
        var path = Path.Combine(ModelDirectory, $"ggml-{modelSize.ToString().ToLowerInvariant()}.bin");
        if (File.Exists(path))
        {
            Log.Speech.Info($"Using cached Whisper model: {path}");
            return path;
        }

        Log.Speech.Info($"Downloading Whisper model ({modelSize}) to {path}");
        await using var modelStream = await WhisperGgmlDownloader.GetGgmlModelAsync(modelSize, cancellationToken: cancellationToken);
        await using var fileStream = File.Create(path);
        await modelStream.CopyToAsync(fileStream, cancellationToken);
        Log.Speech.Info($"Whisper model download complete: {path}");
        return path;
    }

    public async IAsyncEnumerable<TranscriptionChunk> StartAsync(
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken cancellationToken)
    {
        var modelPath = await EnsureModelAsync(modelSize, cancellationToken);
        try
        {
            _factory = WhisperFactory.FromPath(modelPath);
        }
        catch (Exception ex)
        {
            // The one failure mode that's bitten this port before: a missing native runtime
            // dependency (Visual C++ Redistributable) surfaces here as a generic "Cannot load
            // the library" message with no indication why - see CLAUDE.md's diagnosis notes.
            Log.Speech.Error($"WhisperFactory.FromPath failed for model={modelPath}", ex);
            throw;
        }

        var builder = _factory.CreateBuilder().WithLanguage("auto");
        if (BiasPhrases.Count > 0)
        {
            builder = builder.WithPrompt(string.Join(", ", BiasPhrases));
        }
        _processor = builder.Build();

        _channel = Channel.CreateUnbounded<TranscriptionChunk>();
        await foreach (var chunk in _channel.Reader.ReadAllAsync(cancellationToken))
        {
            yield return chunk;
        }
    }

    public ValueTask FeedAsync(AudioChunk chunk)
    {
        _pcmBuffer.AddRange(chunk.Pcm16);
        return ValueTask.CompletedTask;
    }

    public async ValueTask FinishAsync()
    {
        if (_processor is null || _channel is null) return;

        var samples = Pcm16ToFloat(_pcmBuffer.ToArray());
        var text = new System.Text.StringBuilder();

        await foreach (var result in _processor.ProcessAsync(samples))
        {
            text.Append(result.Text);
        }

        await _channel.Writer.WriteAsync(new TranscriptionChunk(text.ToString().Trim(), true));
        _channel.Writer.Complete();
    }

    private static float[] Pcm16ToFloat(byte[] pcm)
    {
        var samples = new float[pcm.Length / 2];
        for (var i = 0; i < samples.Length; i++)
        {
            samples[i] = BitConverter.ToInt16(pcm, i * 2) / 32768f;
        }
        return samples;
    }

    public async ValueTask DisposeAsync()
    {
        _processor?.Dispose();
        _factory?.Dispose();
        _pcmBuffer.Clear();
        await ValueTask.CompletedTask;
    }
}
