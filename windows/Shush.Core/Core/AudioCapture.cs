using System.IO;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace Shush.Core.Core;

/// <summary>
/// Captures microphone audio via WASAPI, resamples to 16 kHz mono 16-bit PCM (Whisper's
/// required input format — simpler than the Mac version's per-engine format negotiation,
/// since Windows has one target engine format instead of three), and reports a smoothed
/// level for the waveform.
///
/// Mirrors <c>AudioCapture.swift</c>'s VAD-tail behavior: once speech drops below threshold,
/// keep feeding audio for <see cref="VadTailSeconds"/> before actually stopping, so a
/// streaming engine doesn't lose trailing recognition context.
/// </summary>
public sealed class AudioCapture : IDisposable
{
    private const int TargetSampleRate = 16_000;
    private WasapiCapture? _capture;
    private MediaFoundationResampler? _resampler;

    public void Start(
        string? microphoneDeviceId,
        bool vadEnabled,
        double vadTailSeconds,
        Action<AudioChunk> onBuffer,
        Action<float> onLevel)
    {
        Stop();

        var device = ResolveDevice(microphoneDeviceId);
        _capture = new WasapiCapture(device);

        var inFormat = _capture.WaveFormat;
        var outFormat = new WaveFormat(TargetSampleRate, 16, 1);

        // VAD state: tracks how long the signal has been below threshold; buffers keep
        // flowing through the tail window rather than cutting off the instant it drops.
        var silenceStart = (DateTime?)null;
        const float silenceThreshold = 0.02f;

        _capture.DataAvailable += (_, e) =>
        {
            var floatSamples = ToFloatMono(e.Buffer, e.BytesRecorded, inFormat);
            var level = Rms(floatSamples);
            onLevel(level);

            if (vadEnabled)
            {
                if (level < silenceThreshold)
                {
                    silenceStart ??= DateTime.UtcNow;
                    if ((DateTime.UtcNow - silenceStart.Value).TotalSeconds > vadTailSeconds) return;
                }
                else
                {
                    silenceStart = null;
                }
            }

            var pcm16 = Resample(e.Buffer, e.BytesRecorded, inFormat, outFormat);
            onBuffer(new AudioChunk(pcm16, TargetSampleRate));
        };

        _capture.StartRecording();
    }

    public void Stop()
    {
        _capture?.StopRecording();
        _capture?.Dispose();
        _capture = null;
        _resampler?.Dispose();
        _resampler = null;
    }

    private static MMDevice? ResolveDevice(string? deviceId)
    {
        using var enumerator = new MMDeviceEnumerator();
        if (deviceId is null) return enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
        return enumerator.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active)
            .FirstOrDefault(d => d.ID == deviceId)
            ?? enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
    }

    /// <summary>Lists input devices for the microphone picker.</summary>
    public static IReadOnlyList<(string Id, string Name)> ListInputDevices()
    {
        using var enumerator = new MMDeviceEnumerator();
        return enumerator.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active)
            .Select(d => (d.ID, d.FriendlyName))
            .ToList();
    }

    private static float[] ToFloatMono(byte[] buffer, int bytesRecorded, WaveFormat format)
    {
        var bytesPerSample = format.BitsPerSample / 8;
        var sampleCount = bytesRecorded / bytesPerSample / format.Channels;
        var result = new float[sampleCount];

        for (var i = 0; i < sampleCount; i++)
        {
            float sum = 0;
            for (var c = 0; c < format.Channels; c++)
            {
                var offset = (i * format.Channels + c) * bytesPerSample;
                sum += format.BitsPerSample switch
                {
                    16 => BitConverter.ToInt16(buffer, offset) / 32768f,
                    32 when format.Encoding == WaveFormatEncoding.IeeeFloat => BitConverter.ToSingle(buffer, offset),
                    _ => 0,
                };
            }
            result[i] = sum / format.Channels;
        }

        return result;
    }

    private static float Rms(float[] samples)
    {
        if (samples.Length == 0) return 0;
        double sumSquares = 0;
        foreach (var s in samples) sumSquares += s * s;
        return (float)Math.Sqrt(sumSquares / samples.Length);
    }

    /// <summary>
    /// Converts one buffer of captured audio straight to 16 kHz mono 16-bit PCM bytes, via a
    /// throwaway <see cref="MediaFoundationResampler"/> fed exactly that buffer. Simpler than
    /// keeping a persistent resampler across calls, at the cost of some redundant setup per
    /// buffer — acceptable since buffers arrive on the order of tens of milliseconds apart,
    /// not per-sample.
    /// </summary>
    private static byte[] Resample(byte[] buffer, int bytesRecorded, WaveFormat inFormat, WaveFormat outFormat)
    {
        using var sourceStream = new RawSourceWaveStream(new MemoryStream(buffer, 0, bytesRecorded), inFormat);
        using var resampler = new MediaFoundationResampler(sourceStream, outFormat) { ResamplerQuality = 60 };

        using var output = new MemoryStream();
        var chunk = new byte[outFormat.AverageBytesPerSecond];
        int read;
        while ((read = resampler.Read(chunk, 0, chunk.Length)) > 0)
        {
            output.Write(chunk, 0, read);
        }
        return output.ToArray();
    }

    public void Dispose() => Stop();
}
