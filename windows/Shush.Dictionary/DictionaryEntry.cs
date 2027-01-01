using System.Text.Json.Serialization;

namespace Shush.Dictionary;

/// <summary>
/// One thing the dictionary knows.
///
/// Two kinds, because the two jobs are genuinely different:
///
/// - <see cref="Kind.Term"/> — a word or phrase the engine should know exists: "Anthropic",
///   "Vercel". Feeds engine biasing only; it has no "wrong" spelling to correct.
/// - <see cref="Kind.Correction"/> — a mapping: when you hear X, write Y. "cloud code" →
///   "Claude Code". Feeds both biasing (on Y, the correct form) and the correction pass
///   (X → Y).
/// </summary>
public sealed record DictionaryEntry
{
    public enum Kind
    {
        Term,
        Correction,
    }

    public Guid Id { get; init; } = Guid.NewGuid();
    public Kind EntryKind { get; init; }

    /// <summary>
    /// The correct text. For <see cref="Kind.Term"/> this is the word itself; for
    /// <see cref="Kind.Correction"/> it's Y — what gets written. Either way this is what the
    /// engine gets biased toward.
    /// </summary>
    public string Write { get; init; } = "";

    /// <summary>For <see cref="Kind.Correction"/> only: the X in "when you hear X". Empty for Term.</summary>
    public string Hear { get; init; } = "";

    /// <summary>
    /// Disabled entries stay in the file but stop affecting anything, so you can test whether
    /// a rule is helping without deleting it.
    /// </summary>
    public bool IsEnabled { get; init; } = true;

    /// <summary>What the word means, in the user's own words. Empty if not given.</summary>
    public string Note { get; init; } = "";

    /// <summary>
    /// For <see cref="Kind.Correction"/> only: replace only when the sentence calls for the new
    /// word ("When it fits"), instead of every time.
    /// </summary>
    public bool OnlyWhenFits { get; init; }

    public static DictionaryEntry Term(string word) => new() { EntryKind = Kind.Term, Write = word };

    public static DictionaryEntry Correction(string hear, string write) =>
        new() { EntryKind = Kind.Correction, Write = write, Hear = hear };

    /// <summary>
    /// How this entry reads in the plain-text file. A note goes on a comment line above it, and a
    /// "When it fits" rule is written as a comment too (<c># fits:</c>), so an app that can't
    /// judge the sentence leaves the word alone.
    /// </summary>
    [JsonIgnore]
    public string FileLine
    {
        get
        {
            var body = EntryKind == Kind.Correction ? $"{Hear} -> {Write}" : Write;
            var line = IsEnabled ? body : $"# off: {body}";
            if (OnlyWhenFits && EntryKind == Kind.Correction)
            {
                line = IsEnabled ? $"# fits: {body}" : $"# fits: off: {body}";
            }
            var note = string.Join(' ', Note.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries));
            return note.Length == 0 ? line : $"# note: {note}\n{line}";
        }
    }
}

/// <summary>
/// A reason an entry looks likely to fire on text you didn't mean it to.
///
/// Surfaced in the UI when an entry is added — the spec's "warn me if an entry looks like it
/// would match something common". Never blocks; you may genuinely want to rewrite a common
/// word, and it's your dictionary.
/// </summary>
public sealed record DictionaryWarning(string Message)
{
    /// <summary>
    /// Ordinary English words that would fire constantly if used as a whole trigger.
    /// Deliberately short — this catches the obvious foot-guns, not every possible one.
    /// </summary>
    private static readonly HashSet<string> Common = new(StringComparer.Ordinal)
    {
        "a", "about", "all", "also", "and", "any", "are", "as", "at", "back", "be", "because",
        "but", "by", "call", "can", "case", "check", "class", "close", "cloud", "code", "come",
        "could", "data", "day", "did", "do", "does", "down", "each", "even", "file", "find",
        "first", "for", "from", "get", "give", "go", "good", "great", "group", "had", "has",
        "have", "he", "her", "here", "him", "his", "how", "if", "in", "into", "is", "it",
        "its", "just", "key", "know", "like", "line", "list", "look", "make", "man", "many",
        "may", "me", "more", "most", "my", "need", "new", "no", "not", "now", "number", "of",
        "off", "on", "one", "only", "open", "or", "other", "our", "out", "over", "page",
        "part", "people", "point", "put", "read", "right", "run", "said", "same", "say",
        "see", "set", "she", "should", "show", "side", "so", "some", "state", "still", "such",
        "take", "team", "test", "than", "that", "the", "their", "them", "then", "there",
        "these", "they", "thing", "think", "this", "time", "to", "two", "type", "up", "us",
        "use", "user", "very", "want", "was", "way", "we", "well", "were", "what", "when",
        "where", "which", "who", "will", "with", "word", "work", "would", "year", "you",
        "your",
    };

    /// <summary>Returns warnings for <paramref name="entry"/>, or empty if it looks safe.</summary>
    public static IReadOnlyList<DictionaryWarning> Check(DictionaryEntry entry)
    {
        // Only the trigger side can misfire. A Term is never matched against text.
        if (entry.EntryKind != DictionaryEntry.Kind.Correction) return [];

        var trigger = entry.Hear.Trim();
        // A "When it fits" rule reads the sentence first, so an ordinary word is fine there.
        if (trigger.Length == 0 || entry.OnlyWhenFits) return [];

        var warnings = new List<DictionaryWarning>();
        var words = trigger.ToLowerInvariant().Split(new[] { ' ', '-' }, StringSplitOptions.RemoveEmptyEntries);

        if (words.Length == 1)
        {
            var only = words[0];
            if (Common.Contains(only))
            {
                warnings.Add(new DictionaryWarning(
                    $"“{trigger}” is an ordinary word. This will rewrite every use of it, "
                    + "not just the ones you mean. Consider a longer phrase."));
            }
            else if (only.Length <= 3)
            {
                warnings.Add(new DictionaryWarning(
                    $"“{trigger}” is very short and will match often. Consider a longer phrase."));
            }
        }

        if (string.Equals(entry.Write.Trim(), trigger, StringComparison.OrdinalIgnoreCase))
        {
            warnings.Add(new DictionaryWarning(
                $"This rewrites “{trigger}” to itself, so it will never change anything."));
        }

        return warnings;
    }
}
