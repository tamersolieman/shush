using System.Threading.Channels;
using Shush.Core.Core;
using Windows.Globalization;
using Windows.Media.SpeechRecognition;

namespace Shush.Core.Transcription;

/// <summary>
/// Built into Windows, no download — the counterpart to Apple's on-device
/// <c>SpeechTranscriber</c>. Streams partial hypotheses live, same as the Mac's Apple engine.
/// Weaker accuracy and language coverage than Whisper; exists mainly so compare mode has a
/// second engine and there is a zero-download default.
/// </summary>
public sealed class WindowsSpeechEngine(string languageTag = "en-US") : ITranscriptionEngine
{
    public IReadOnlyList<string> BiasPhrases { get; set; } = [];
    public bool ShowsLiveText => true;

    private SpeechRecognizer? _recognizer;
    private Channel<TranscriptionChunk>? _channel;
    private string _latest = "";

    public async IAsyncEnumerable<TranscriptionChunk> StartAsync(
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken cancellationToken)
    {
        var language = new Language(languageTag);
        _recognizer = new SpeechRecognizer(language);

        if (BiasPhrases.Count > 0)
        {
            var listConstraint = new SpeechRecognitionListConstraint(BiasPhrases, "dictionary");
            _recognizer.Constraints.Add(listConstraint);
        }
        // Dictation grammar alongside the list constraint so free-form speech still works —
        // a list-only constraint would restrict recognition to just the biased phrases.
        _recognizer.Constraints.Add(new SpeechRecognitionTopicConstraint(SpeechRecognitionScenario.Dictation, "dictation"));
        await _recognizer.CompileConstraintsAsync();

        _channel = Channel.CreateUnbounded<TranscriptionChunk>();

        _recognizer.HypothesisGenerated += (_, e) =>
        {
            _latest = e.Hypothesis.Text;
            _channel?.Writer.TryWrite(new TranscriptionChunk(_latest, false));
        };
        _recognizer.ContinuousRecognitionSession.ResultGenerated += (_, e) =>
        {
            _latest = e.Result.Text;
            _channel?.Writer.TryWrite(new TranscriptionChunk(_latest, false));
        };

        await _recognizer.ContinuousRecognitionSession.StartAsync();

        await foreach (var chunk in _channel.Reader.ReadAllAsync(cancellationToken))
        {
            yield return chunk;
        }
    }

    /// <summary>
    /// Windows' speech APIs pull audio from the default capture device themselves rather than
    /// accepting fed buffers — unlike Whisper here (and every engine on the Mac side), there
    /// is nothing to feed. <see cref="AudioCapture"/> still runs for the waveform/VAD, its
    /// buffers are just not routed here.
    /// </summary>
    public ValueTask FeedAsync(AudioChunk chunk) => ValueTask.CompletedTask;

    public async ValueTask FinishAsync()
    {
        if (_recognizer is null || _channel is null) return;
        await _recognizer.ContinuousRecognitionSession.StopAsync();
        await _channel.Writer.WriteAsync(new TranscriptionChunk(_latest, true));
        _channel.Writer.Complete();
    }

    public async ValueTask DisposeAsync()
    {
        _recognizer?.Dispose();
        await ValueTask.CompletedTask;
    }
}
