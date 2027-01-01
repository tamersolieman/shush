using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;

namespace Shush.Core.Transcription;

/// <summary>
/// The TinyASR Arabic model and its voice detector (about 33 MB), downloaded the first time
/// Arabic is used. The same pinned files as <c>ArabicModel.swift</c>.
/// </summary>
public static class ArabicModel
{
    private const string Revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239";

    private sealed record ModelFile(string Name, long Bytes, string Sha256);

    private static readonly ModelFile[] Files =
    [
        new("ar.tzf", 31_288_180, "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3"),
        new("silero_vad.onnx", 1_936_861, "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
    ];

    private static string Folder => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "Models", "tinyasr-" + Revision[..8]);

    public static string SpeechPath => Path.Combine(Folder, Files[0].Name);
    public static string VoiceDetectorPath => Path.Combine(Folder, Files[1].Name);
    public static bool IsInstalled => Files.All(f => File.Exists(Path.Combine(Folder, f.Name)));

    /// <summary>Downloads whatever is missing. <paramref name="progress"/> runs from 0 to 100.</summary>
    public static async Task InstallAsync(Action<int> progress, CancellationToken cancellationToken = default)
    {
        Directory.CreateDirectory(Folder);
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        var total = Files.Sum(f => f.Bytes);
        long done = 0;

        foreach (var file in Files)
        {
            var destination = Path.Combine(Folder, file.Name);
            if (!File.Exists(destination))
            {
                var packed = destination + ".gz";
                var url = $"https://huggingface.co/TelegramMessenger/TinyASR/resolve/{Revision}/models/{file.Name}.gz";
                try
                {
                    using (var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, cancellationToken))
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

    private static void Unpack(string packed, string sha256, string destination)
    {
        using (var stream = File.OpenRead(packed))
        {
            var digest = Convert.ToHexString(SHA256.HashData(stream));
            if (!digest.Equals(sha256, StringComparison.OrdinalIgnoreCase))
            {
                throw new TranscriptionException("The downloaded Arabic model is damaged.");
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
