using System.Net.Http;
using System.Text.Json;

namespace Shush.Core.Support;

/// <summary>
/// Looks for a newer Windows build. It only reads a version number from the Shush website;
/// downloading and installing stay with the person.
/// </summary>
public static class UpdateChecker
{
    private const string Feed = "https://tamersolieman.com/apps/shush/latest.json";

    /// <summary>
    /// Redirects to the newest installer. Fixed here rather than read from the feed, so the feed
    /// can't send anyone elsewhere.
    /// </summary>
    public const string DownloadLink = "https://tamersolieman.com/apps/shush/download/windows";

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(30) };

    /// <returns>The newer version, or null when this one is current or the check failed.</returns>
    public static async Task<string?> NewerThanAsync(Version current)
    {
        try
        {
            return NewerIn(await Http.GetStringAsync(Feed), current);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return null;
        }
    }

    /// <returns>The Windows version in the website's <c>latest.json</c> if it is newer, otherwise null.</returns>
    public static string? NewerIn(string json, Version current)
    {
        try
        {
            using var feed = JsonDocument.Parse(json);
            var text = feed.RootElement.GetProperty("platforms").GetProperty("windows").GetProperty("version").GetString();
            return Version.TryParse(text, out var latest) && latest > new Version(current.Major, current.Minor, Math.Max(current.Build, 0))
                ? text
                : null;
        }
        // Not JSON (an error page), or no Windows installer is listed.
        catch (Exception ex) when (ex is JsonException or KeyNotFoundException or InvalidOperationException)
        {
            return null;
        }
    }
}
