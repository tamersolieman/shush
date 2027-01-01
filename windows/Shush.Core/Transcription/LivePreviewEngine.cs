using System.Threading.Channels;
using Shush.Core.Core;
using Shush.Core.Support;

namespace Shush.Core.Transcription;

/// <summary>
/// Shows words while the key is held for an engine that only answers on release: TinyASR's live
/// text fills the floating bar, and the text typed is still the main engine's. Without the
/// preview's model, or if it fails, dictation carries on with no live words.
/// </summary>
public sealed class LivePreviewEngine(ITranscriptionEngine main) : ITranscriptionEngine
{
    private readonly ITranscriptionEngine? _preview =
        SpeechModel.EnglishPreview.IsInstalled ? TinyAsrEngine.EnglishPreview() : null;
    private readonly Channel<TranscriptionChunk> _output = Channel.CreateUnbounded<TranscriptionChunk>();
    private volatile bool _released;

    public IReadOnlyList<string> BiasPhrases
    {
        get => main.BiasPhrases;
        set
        {
            main.BiasPhrases = value;
            if (_preview is not null) _preview.BiasPhrases = value;
        }
    }

    public bool ShowsLiveText => _preview is not null;

    public async IAsyncEnumerable<TranscriptionChunk> StartAsync(
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken cancellationToken)
    {
        _ = ForwardPreviewAsync(cancellationToken);
        _ = ForwardMainAsync(cancellationToken);
        await foreach (var chunk in _output.Reader.ReadAllAsync(cancellationToken))
        {
            yield return chunk;
        }
    }

    private async Task ForwardMainAsync(CancellationToken cancellationToken)
    {
        try
        {
            await foreach (var chunk in main.StartAsync(cancellationToken)) _output.Writer.TryWrite(chunk);
            _output.Writer.TryComplete();
        }
        catch (Exception ex)
        {
            _output.Writer.TryComplete(ex);
        }
    }

    private async Task ForwardPreviewAsync(CancellationToken cancellationToken)
    {
        if (_preview is null) return;
        try
        {
            await foreach (var chunk in _preview.StartAsync(cancellationToken))
            {
                if (!_released) _output.Writer.TryWrite(chunk with { IsFinal = false });
            }
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Live preview failed", ex);
        }
    }

    public async ValueTask FeedAsync(AudioChunk chunk)
    {
        await main.FeedAsync(chunk);
        if (_preview is not null) await _preview.FeedAsync(chunk);
    }

    public async ValueTask FinishAsync()
    {
        _released = true;
        if (_preview is not null) await _preview.DisposeAsync();
        await main.FinishAsync();
    }

    public async ValueTask DisposeAsync()
    {
        _released = true;
        if (_preview is not null) await _preview.DisposeAsync();
        await main.DisposeAsync();
    }
}
