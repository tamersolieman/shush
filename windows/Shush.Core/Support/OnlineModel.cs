using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Shush.Dictionary;

namespace Shush.Core.Support;

public enum OnlineProvider { Gemini, OpenAI, Anthropic, Other }

/// <summary>
/// The optional online model behind rewrite, smart cleanup and "When it fits": any service with
/// an OpenAI-style chat endpoint, called with the user's own key. Nothing is sent unless a key is
/// saved and one of those features is used. Text is never logged.
/// </summary>
public static class OnlineModel
{
    private const string KeyName = "online-model-key";
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(30) };

    public static string DefaultUrl(OnlineProvider provider) => provider switch
    {
        OnlineProvider.Gemini => "https://generativelanguage.googleapis.com/v1beta/openai/",
        OnlineProvider.OpenAI => "https://api.openai.com/v1/",
        OnlineProvider.Anthropic => "https://api.anthropic.com/v1/",
        _ => "",
    };

    public static string DefaultModel(OnlineProvider provider) => provider switch
    {
        OnlineProvider.Gemini => "gemini-flash-latest",
        OnlineProvider.Anthropic => "claude-haiku-5-5",
        _ => "",
    };

    public static string? Key
    {
        get => SecretStore.Read(KeyName);
        set => SecretStore.Write(KeyName, value?.Trim());
    }

    public static bool IsReady =>
        !string.IsNullOrEmpty(Key) && Settings.Shared.OnlineUrl.Length > 0 && Settings.Shared.OnlineModelName.Length > 0;

    public const string NotReady = "This needs an online model. Add your own API key in Settings, under Online model.";

    /// <exception cref="OnlineModelException">With a message that can be shown.</exception>
    public static async Task<string> CompleteAsync(
        string system, string user, double temperature, int maxTokens, CancellationToken cancellationToken)
    {
        var key = Key;
        var url = Settings.Shared.OnlineUrl.TrimEnd('/');
        if (string.IsNullOrEmpty(key) || !IsReady) throw new OnlineModelException(NotReady);
        // The key travels in a header, so only over an encrypted connection (or to this PC).
        if (!Uri.TryCreate(url + "/chat/completions", UriKind.Absolute, out var address)
            || (address.Scheme != Uri.UriSchemeHttps && !address.IsLoopback))
        {
            throw new OnlineModelException("The service address has to start with https://.");
        }

        using var request = new HttpRequestMessage(HttpMethod.Post, address);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
        request.Content = JsonContent.Create(new
        {
            model = Settings.Shared.OnlineModelName,
            temperature,
            max_tokens = maxTokens,
            messages = new[]
            {
                new { role = "system", content = system },
                new { role = "user", content = user },
            },
        });

        try
        {
            using var response = await Http.SendAsync(request, cancellationToken);
            var body = await response.Content.ReadAsStringAsync(cancellationToken);
            if (!response.IsSuccessStatusCode)
            {
                Log.Correction.Error($"Online model answered {(int)response.StatusCode}");
                throw new OnlineModelException((int)response.StatusCode switch
                {
                    401 or 403 => "The service refused the API key. Check it in Settings.",
                    404 => "The service does not know that model. Check its name in Settings.",
                    429 => "The service says you have reached your limit. Try again later.",
                    var code => $"The service answered with an error ({code}).",
                });
            }
            using var json = JsonDocument.Parse(body);
            var content = json.RootElement.GetProperty("choices")[0].GetProperty("message").GetProperty("content");
            return (content.GetString() ?? "").Trim();
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or KeyNotFoundException
            or InvalidOperationException or IndexOutOfRangeException)
        {
            throw new OnlineModelException("Couldn’t reach the online model. Check your connection and settings.");
        }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new OnlineModelException("The online model took too long.");
        }
    }

    /// <summary>The cleanup pass with the online model. Null means: use the rules instead.</summary>
    public static async Task<string?> CleanupAsync(string text, IReadOnlyList<string> terms)
    {
        if (!IsReady) return null;
        var polish = Settings.Shared.PolishWriting;
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(6));
        try
        {
            var cleaned = await CompleteAsync(
                ModelPrompts.Cleanup(Settings.Shared.RemoveFillerWords, polish, terms),
                ModelPrompts.CleanupRequest(text), polish ? 0.3 : 0.1, 1200, timeout.Token);
            return CleanupGuard.IsPlausible(text, cleaned, polish) ? cleaned : null;
        }
        catch (Exception ex) when (ex is OnlineModelException or OperationCanceledException)
        {
            Log.Correction.Info("Smart cleanup unavailable, using rules");
            return null;
        }
    }

    /// <summary>Judges the "When it fits" places. Anything unclear or slow keeps the heard word.</summary>
    public static async Task<(string Text, IReadOnlyList<FitChange> Changes)> FitAsync(
        DictionaryCorrector corrector, string text)
    {
        var candidates = corrector.FitCandidates(text).Take(4).ToList();
        if (candidates.Count == 0 || !IsReady) return (text, []);
        using var timeout = new CancellationTokenSource(TimeSpan.FromMilliseconds(3500));
        var verdicts = await Task.WhenAll(candidates.Select(async candidate =>
        {
            var (system, user) = ModelPrompts.Fit(candidate);
            try
            {
                return ModelPrompts.IsYes(await CompleteAsync(system, user, 0, 16, timeout.Token));
            }
            catch (Exception ex) when (ex is OnlineModelException or OperationCanceledException)
            {
                return false;
            }
        }));
        var accepted = candidates.Where((_, i) => verdicts[i]).ToList();
        return accepted.Count == 0 ? (text, []) : DictionaryCorrector.Replacing(accepted, text);
    }

    /// <exception cref="OnlineModelException">With a message that can be shown.</exception>
    public static async Task<string> RewriteAsync(
        string text, Tone tone, IReadOnlyList<string> terms, CancellationToken cancellationToken)
    {
        var words = text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
        if (words > ModelPrompts.RewriteWordLimit)
        {
            throw new OnlineModelException(
                $"You selected {words} words. The limit is {ModelPrompts.RewriteWordLimit}. Select a shorter part.");
        }
        var temperature = tone switch { Tone.Fix => 0.1, Tone.Enhance or Tone.Formal => 0.3, _ => 0.7 };
        var result = await CompleteAsync(
            ModelPrompts.Rewrite(tone, terms), ModelPrompts.RewriteRequest(text), temperature, 2000, cancellationToken);
        if (result.Length == 0) throw new OnlineModelException("The model returned nothing.");
        if (ModelPrompts.IsRefusal(result, text))
        {
            throw new OnlineModelException("The model won’t edit this text, so nothing was changed.");
        }
        return result;
    }
}

public sealed class OnlineModelException(string message) : Exception(message);
