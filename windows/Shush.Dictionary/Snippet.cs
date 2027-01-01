using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shush.Dictionary;

/// <summary>
/// A short spoken cue that expands to a longer block of text: say "my calendly", get the link.
/// Never applied inside a sentence: the cue must be the whole utterance, because there is no undo
/// for text already typed into another app.
/// </summary>
public sealed record Snippet
{
    /// <summary>Not part of the file format; a fresh one is made on every load.</summary>
    [JsonIgnore]
    public Guid Id { get; init; } = Guid.NewGuid();

    [JsonPropertyName("cue")]
    public string Cue { get; init; } = "";

    [JsonPropertyName("enabled")]
    public bool IsEnabled { get; init; } = true;

    [JsonPropertyName("text")]
    public string Text { get; init; } = "";

    /// <summary>
    /// The comparison form of a cue or utterance: no case, accents, punctuation or spacing,
    /// because the engine adds those to what was said and sometimes glues words.
    /// </summary>
    public static string Key(string text) => new(DictionaryFile.Fold(text).Where(char.IsLetterOrDigit).ToArray());

    public static Snippet? Match(string utterance, IEnumerable<Snippet> snippets)
    {
        var spoken = Key(utterance);
        return spoken.Length == 0 ? null : snippets.FirstOrDefault(s => s.IsEnabled && Key(s.Cue) == spoken);
    }
}

/// <summary>
/// The JSON file snippets are stored in and imported from or exported to:
/// <c>[{ "cue": "my calendly", "text": "calendly.com/you" }]</c>.
/// </summary>
public static class SnippetFile
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    /// <exception cref="JsonException">Not a snippet list.</exception>
    public static List<Snippet> Decode(string json) =>
        (JsonSerializer.Deserialize<List<Snippet>>(json.TrimStart('\uFEFF'), Options) ?? [])
        .Where(s => s is { Cue: not null, Text: not null } && Snippet.Key(s.Cue).Length > 0 && s.Text.Length > 0)
        .ToList();

    public static string Encode(IEnumerable<Snippet> snippets) => JsonSerializer.Serialize(snippets, Options);

    /// <summary>A cue that already exists keeps its place and takes the imported text.</summary>
    public static List<Snippet> Merge(IEnumerable<Snippet> imported, IEnumerable<Snippet> existing)
    {
        var merged = existing.ToList();
        foreach (var incoming in imported)
        {
            var index = merged.FindIndex(s => Snippet.Key(s.Cue) == Snippet.Key(incoming.Cue));
            if (index >= 0) merged[index] = merged[index] with { Text = incoming.Text, IsEnabled = incoming.IsEnabled };
            else merged.Add(incoming);
        }
        return merged;
    }
}
