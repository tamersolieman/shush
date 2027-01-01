using System.Net.Http;

namespace Shush.Core.Support;

/// <summary>
/// Looks for a newer Windows build. It only reads a version number from the public release;
/// downloading and installing stay with the person.
/// </summary>
public static class UpdateChecker
{
    private const string Feed = "https://github.com/tamersolieman/shush/releases/download/windows-latest/windows-version.txt";

    /// <summary>Fixed here rather than read from the feed, so the feed can't send anyone elsewhere.</summary>
    public const string DownloadPage = "https://github.com/tamersolieman/shush/releases/tag/windows-latest";

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(30) };

    /// <returns>The newer version, or null when this one is current or the check failed.</returns>
    public static async Task<string?> NewerThanAsync(Version current)
    {
        try
        {
            var text = (await Http.GetStringAsync(Feed)).Trim();
            return Version.TryParse(text, out var latest) && latest > new Version(current.Major, current.Minor, Math.Max(current.Build, 0))
                ? text
                : null;
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return null;
        }
    }
}
