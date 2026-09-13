using Shush.Core.Core;

namespace Shush.Core.Transcription;

/// <summary>A snapshot of the running transcript.</summary>
/// <param name="Text">
/// Always the full transcript so far, not a delta — engines revise earlier words as more
/// audio arrives, so consumers should replace rather than append.
/// </param>
/// <param name="IsFinal">True once the engine has committed everything it will emit.</param>
public sealed record TranscriptionChunk(string Text, bool IsFinal);

/// <summary>
/// The seam that keeps Shush engine-agnostic — mirrors <c>TranscriptionEngine.swift</c>.
///
/// macOS has three engines (Apple/Parakeet/Cohere), all Apple-Silicon-specific. Windows has
/// none of those, so this port ships two: <see cref="WhisperEngine"/> (on-device, batch,
/// resolves on release — the primary engine, matching the "everything runs on-device"
/// philosophy) and <see cref="WindowsSpeechEngine"/> (built-in, streaming, weaker accuracy —
/// exists mainly so compare mode has a second engine and there's a zero-download default).
/// </summary>
public interface ITranscriptionEngine : IAsyncDisposable
{
    /// <summary>Phrases to bias recognition toward (the dictionary's bias list).</summary>
    IReadOnlyList<string> BiasPhrases { get; set; }

    /// <summary>Prepare the model/session. Emits snapshots until <see cref="FinishAsync"/> is called.</summary>
    IAsyncEnumerable<TranscriptionChunk> StartAsync(CancellationToken cancellationToken);

    /// <summary>Feed one buffer of captured microphone audio (16 kHz mono PCM16).</summary>
    ValueTask FeedAsync(AudioChunk chunk);

    /// <summary>Close the session and flush any pending final result.</summary>
    ValueTask FinishAsync();

    /// <summary>Apple's engine shows text live; Windows Speech does too. Whisper only resolves on release.</summary>
    bool ShowsLiveText { get; }
}

public sealed class TranscriptionException(string message) : Exception(message);
