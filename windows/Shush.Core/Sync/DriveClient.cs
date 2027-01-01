using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Shush.Core.Sync;

/// <summary>Reads and writes files in the Drive folder only this app can see.</summary>
internal static class DriveClient
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(60) };

    public static async Task<string?> ReadAsync(string name, CancellationToken cancel)
    {
        var id = await FindAsync(name, cancel);
        return id is null ? null : await ContentAsync(id, cancel);
    }

    /// <summary>Every file of one kind, one per device.</summary>
    public static async Task<List<string>> ReadAllAsync(string kind, CancellationToken cancel)
    {
        var files = await ListAsync($"appProperties has {{key='kind' and value='{kind}'}}", cancel);
        var contents = new List<string>();
        foreach (var file in files) contents.Add(await ContentAsync((string)file!["id"]!, cancel));
        return contents;
    }

    public static async Task WriteAsync(string name, string json, string? kind, CancellationToken cancel)
    {
        if (await FindAsync(name, cancel) is { } id)
        {
            await SendAsync(() => new HttpRequestMessage(
                HttpMethod.Patch, $"https://www.googleapis.com/upload/drive/v3/files/{id}?uploadType=media")
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json"),
            }, cancel);
            return;
        }

        var metadata = new JsonObject { ["name"] = name, ["parents"] = new JsonArray("appDataFolder") };
        if (kind is not null) metadata["appProperties"] = new JsonObject { ["kind"] = kind };
        await SendAsync(() => new HttpRequestMessage(
            HttpMethod.Post, "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart")
        {
            Content = new MultipartContent("related")
            {
                new StringContent(metadata.ToJsonString(), Encoding.UTF8, "application/json"),
                new StringContent(json, Encoding.UTF8, "application/json"),
            },
        }, cancel);
    }

    private static async Task<string?> FindAsync(string name, CancellationToken cancel)
    {
        var files = await ListAsync($"name='{name}'", cancel);
        return (string?)files.OrderByDescending(f => (string?)f!["modifiedTime"]).FirstOrDefault()?["id"];
    }

    private static async Task<JsonArray> ListAsync(string query, CancellationToken cancel)
    {
        var url = "https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&pageSize=1000"
            + $"&q={Uri.EscapeDataString(query)}&fields={Uri.EscapeDataString("files(id,name,modifiedTime)")}";
        var text = await SendAsync(() => new HttpRequestMessage(HttpMethod.Get, url), cancel);
        return JsonNode.Parse(text)?["files"] as JsonArray ?? [];
    }

    private static Task<string> ContentAsync(string id, CancellationToken cancel) => SendAsync(
        () => new HttpRequestMessage(HttpMethod.Get, $"https://www.googleapis.com/drive/v3/files/{id}?alt=media"), cancel);

    private static async Task<string> SendAsync(Func<HttpRequestMessage> build, CancellationToken cancel)
    {
        var token = await GoogleAuth.AccessTokenAsync(cancel);
        var refreshed = false;
        for (var attempt = 0; ; attempt++)
        {
            using var request = build();
            request.Headers.Authorization = new("Bearer", token);
            using var response = await Http.SendAsync(request, cancel);
            var text = await response.Content.ReadAsStringAsync(cancel);
            if (response.IsSuccessStatusCode) return text;

            if (response.StatusCode == HttpStatusCode.Unauthorized && !refreshed)
            {
                refreshed = true;
                token = await GoogleAuth.AccessTokenAsync(cancel, forceRefresh: true);
                continue;
            }
            if ((response.StatusCode == HttpStatusCode.TooManyRequests || (int)response.StatusCode >= 500) && attempt < 2)
            {
                await Task.Delay(TimeSpan.FromSeconds(attempt + 1), cancel);
                continue;
            }
            throw new SyncException($"Drive error {(int)response.StatusCode}.");
        }
    }
}
