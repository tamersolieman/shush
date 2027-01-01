namespace Shush.Core.Core;

/// <summary>
/// One buffer of captured audio, 16-bit signed PCM, mono, at whatever sample rate
/// <see cref="AudioCapture"/> was configured for (16 kHz — Whisper's required input rate).
/// </summary>
public sealed record AudioChunk(byte[] Pcm16, int SampleRate);
