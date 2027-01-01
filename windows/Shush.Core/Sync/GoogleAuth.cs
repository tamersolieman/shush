using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Shush.Core.Support;

namespace Shush.Core.Sync;

public sealed class SyncException(string message) : Exception(message);

/// <summary>
/// Google sign-in for a desktop app: the browser asks, and answers on a port this app listens
/// on, with PKCE. Mirrors <c>GoogleAuthService.swift</c> and uses the same app registration,
/// so the Mac and Windows see the same hidden Drive folder.
/// </summary>
public static class GoogleAuth
{
    private const string ClientId = "97943787374-oaffa7jrpnank77o404ip9tbkhp9er63.apps.googleusercontent.com";
    private const string Scope = "https://www.googleapis.com/auth/drive.appdata openid email";
    private const string TokenUrl = "https://oauth2.googleapis.com/token";
    private const string TokenName = "google-tokens";

    /// <summary>The app registration's secret is not in the public code: it is typed into Settings once.</summary>
    public const string SecretName = "google-client-secret";

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(60) };
    private static readonly SemaphoreSlim Refreshing = new(1, 1);

    private sealed record Tokens(string AccessToken, string RefreshToken, DateTime ExpiresAt);

    private static Tokens? Load()
    {
        var json = SecretStore.Read(TokenName);
        return string.IsNullOrEmpty(json) ? null : JsonSerializer.Deserialize<Tokens>(json);
    }

    private static void Store(Tokens tokens) => SecretStore.Write(TokenName, JsonSerializer.Serialize(tokens));

    public static bool IsSignedIn => Load() is not null;

    public static bool HasSecret => !string.IsNullOrWhiteSpace(SecretStore.Read(SecretName));

    /// <returns>The signed-in email address.</returns>
    public static async Task<string?> SignInAsync(CancellationToken cancel)
    {
        if (!HasSecret) throw new SyncException("Paste the Google client secret first.");

        var verifier = Random(32);
        var challenge = Base64Url(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
        var state = Random(16);

        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        try
        {
            var redirect = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/oauth-callback";
            var url = "https://accounts.google.com/o/oauth2/v2/auth?response_type=code"
                + $"&client_id={ClientId}&redirect_uri={Uri.EscapeDataString(redirect)}&scope={Uri.EscapeDataString(Scope)}"
                + $"&code_challenge={challenge}&code_challenge_method=S256&state={state}&access_type=offline&prompt=consent";
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });

            using var wait = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            wait.CancelAfter(TimeSpan.FromMinutes(5));
            var code = await RedirectedCodeAsync(listener, state, wait.Token);

            var reply = await PostAsync(new()
            {
                ["grant_type"] = "authorization_code",
                ["code"] = code,
                ["redirect_uri"] = redirect,
                ["code_verifier"] = verifier,
            }, cancel);
            Store(new Tokens(
                (string)reply["access_token"]!,
                (string)reply["refresh_token"]!,
                DateTime.UtcNow.AddSeconds((double)reply["expires_in"]!)));
        }
        finally
        {
            listener.Stop();
        }

        using var request = new HttpRequestMessage(HttpMethod.Get, "https://www.googleapis.com/oauth2/v3/userinfo");
        request.Headers.Authorization = new("Bearer", await AccessTokenAsync(cancel));
        using var response = await Http.SendAsync(request, cancel);
        return response.IsSuccessStatusCode
            ? (string?)JsonNode.Parse(await response.Content.ReadAsStringAsync(cancel))?["email"]
            : null;
    }

    private static async Task<string> RedirectedCodeAsync(TcpListener listener, string state, CancellationToken cancel)
    {
        while (true)
        {
            using var client = await listener.AcceptTcpClientAsync(cancel);
            var stream = client.GetStream();
            using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
            var line = await reader.ReadLineAsync(cancel) ?? "";
            var target = line.Split(' ').ElementAtOrDefault(1) ?? "";
            var query = target.Contains('?') ? target[(target.IndexOf('?') + 1)..] : "";
            var values = query.Split('&', StringSplitOptions.RemoveEmptyEntries)
                .Select(pair => pair.Split('=', 2))
                .Where(pair => pair.Length == 2)
                .ToDictionary(pair => pair[0], pair => Uri.UnescapeDataString(pair[1]));
            if (values.Count == 0) continue; // the browser asking for an icon

            var body = "<html><meta charset=utf-8><body style='font-family:sans-serif'>You can close this window and go back to Shush.</body></html>";
            var answer = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n"
                + $"Content-Length: {Encoding.UTF8.GetByteCount(body)}\r\n\r\n{body}";
            await stream.WriteAsync(Encoding.UTF8.GetBytes(answer), cancel);

            if (values.GetValueOrDefault("state") != state || values.GetValueOrDefault("code") is not { } code)
            {
                throw new SyncException("Sign-in was cancelled or interrupted.");
            }
            return code;
        }
    }

    public static async Task<string> AccessTokenAsync(CancellationToken cancel, bool forceRefresh = false)
    {
        await Refreshing.WaitAsync(cancel);
        try
        {
            var tokens = Load() ?? throw new SyncException("Not signed in.");
            if (!forceRefresh && tokens.ExpiresAt > DateTime.UtcNow.AddSeconds(60)) return tokens.AccessToken;

            var reply = await PostAsync(new()
            {
                ["grant_type"] = "refresh_token",
                ["refresh_token"] = tokens.RefreshToken,
            }, cancel);
            var updated = new Tokens(
                (string)reply["access_token"]!,
                (string?)reply["refresh_token"] ?? tokens.RefreshToken,
                DateTime.UtcNow.AddSeconds((double)reply["expires_in"]!));
            Store(updated);
            return updated.AccessToken;
        }
        finally
        {
            Refreshing.Release();
        }
    }

    private static async Task<JsonNode> PostAsync(Dictionary<string, string> fields, CancellationToken cancel)
    {
        fields["client_id"] = ClientId;
        fields["client_secret"] = SecretStore.Read(SecretName)?.Trim() ?? "";
        using var response = await Http.PostAsync(TokenUrl, new FormUrlEncodedContent(fields), cancel);
        var text = await response.Content.ReadAsStringAsync(cancel);
        if (!response.IsSuccessStatusCode)
        {
            if (text.Contains("invalid_grant"))
            {
                SecretStore.Write(TokenName, "");
                throw new SyncException("Google access was revoked. Sign in again.");
            }
            throw new SyncException(text.Contains("invalid_client")
                ? "Google did not accept the client secret."
                : $"Google sign-in failed ({(int)response.StatusCode}).");
        }
        return JsonNode.Parse(text)!;
    }

    public static async Task SignOutAsync()
    {
        if (Load() is { } tokens)
        {
            try
            {
                using var response = await Http.PostAsync(
                    "https://oauth2.googleapis.com/revoke",
                    new FormUrlEncodedContent(new Dictionary<string, string> { ["token"] = tokens.RefreshToken }));
            }
            catch (HttpRequestException)
            {
                // Signing out on this PC still happens when offline.
            }
        }
        SecretStore.Write(TokenName, "");
    }

    private static string Random(int bytes) => Base64Url(RandomNumberGenerator.GetBytes(bytes));

    private static string Base64Url(byte[] bytes) =>
        Convert.ToBase64String(bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=');
}
