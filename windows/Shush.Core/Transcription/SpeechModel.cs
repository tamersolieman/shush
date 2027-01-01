using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;

namespace Shush.Core.Transcription;

/// <summary>
/// A TinyASR model and its voice detector (about 33 MB), downloaded when first needed. Each file
/// comes from a pinned revision and is unpacked only if it matches its checksum.
/// </summary>
public sealed class SpeechModel
{
    private sealed record ModelFile(string Name, string Url, long Bytes, string Sha256);

    private const string Telegram =
        "https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models";
    private const string Source =
        "https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models";

    /// <summary>The same pinned files as <c>ArabicModel.swift</c>.</summary>
    public static readonly SpeechModel Arabic = new("tinyasr-0b8ad96c",
    [
        new("ar.tzf", $"{Telegram}/ar.tzf.gz", 31_288_180, "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3"),
        new("silero_vad.onnx", $"{Telegram}/silero_vad.onnx.gz", 1_936_861, "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
    ]);

    /// <summary>For the live words while dictating in English. Whisper still writes the text.</summary>
    public static readonly SpeechModel EnglishPreview = new("tinyasr-en-c2e03f26",
    [
        new("en-ru-uk.tzf", $"{Source}/en-ru-uk.tzf.gz", 33400935, "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"),
        new("silero_vad.onnx", $"{Source}/silero_vad.onnx.gz", 1936861, "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
    ]);

    private readonly string _folder;
    private readonly ModelFile[] _files;
    private readonly SemaphoreSlim _installing = new(1, 1);

    private SpeechModel(string folder, ModelFile[] files)
    {
        _folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "Models", folder);
        _files = files;
    }

    public string SpeechPath => Path.Combine(_folder, _files[0].Name);
    public string VoiceDetectorPath => Path.Combine(_folder, _files[1].Name);
    public bool IsInstalled => _files.All(f => File.Exists(Path.Combine(_folder, f.Name)));

    public async Task InstallAsync(Action<int> progress, CancellationToken cancellationToken = default)
    {
        await _installing.WaitAsync(cancellationToken);
        try
        {
        Directory.CreateDirectory(_folder);
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        var total = _files.Sum(f => f.Bytes);
        long done = 0;

        foreach (var file in _files)
        {
            var destination = Path.Combine(_folder, file.Name);
            if (!File.Exists(destination))
            {
                var packed = destination + ".gz";
                try
                {
                    using (var response = await http.GetAsync(file.Url, HttpCompletionOption.ResponseHeadersRead, cancellationToken))
                    {
                        response.EnsureSuccessStatusCode();
                        await using var source = await response.Content.ReadAsStreamAsync(cancellationToken);
                        await using var target = File.Create(packed);
                        var buffer = new byte[81920];
                        long received = 0;
                        int read;
                        while ((read = await source.ReadAsync(buffer, cancellationToken)) > 0)
                        {
                            await target.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                            received += read;
                            progress((int)Math.Min(100, (done + received) * 100 / total));
                        }
                    }
                    Unpack(packed, file.Sha256, destination);
                }
                finally
                {
                    File.Delete(packed);
                }
            }
            done += file.Bytes;
        }
        progress(100);
        }
        finally
        {
            _installing.Release();
        }
    }

    private static void Unpack(string packed, string sha256, string destination)
    {
        using (var stream = File.OpenRead(packed))
        {
            var digest = Convert.ToHexString(SHA256.HashData(stream));
            if (!digest.Equals(sha256, StringComparison.OrdinalIgnoreCase))
            {
                throw new TranscriptionException("The downloaded speech model is damaged.");
            }
        }

        var partial = destination + ".partial";
        using (var source = new GZipStream(File.OpenRead(packed), CompressionMode.Decompress))
        using (var target = File.Create(partial))
        {
            source.CopyTo(target);
        }
        File.Move(partial, destination, overwrite: true);
    }
}
