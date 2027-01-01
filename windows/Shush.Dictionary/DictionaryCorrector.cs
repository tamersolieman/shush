using System.Text;
using System.Text.RegularExpressions;

namespace Shush.Dictionary;

/// <summary>
/// One correction that actually fired, kept so history can show whether the dictionary is
/// earning its place.
/// </summary>
public sealed record AppliedCorrection(string From, string To, int Count);

/// <summary>
/// One place in a text where a "When it fits" rule could apply. <paramref name="Sentence"/> is the
/// sentence as heard, <paramref name="Replaced"/> the same with the word swapped in.
/// </summary>
public sealed record FitCandidate(
    int Index, int Length, string Heard, string Write, string Note, string Sentence, string Replaced);

/// <summary>A "When it fits" replacement that was made, with enough to take it back later.</summary>
public sealed record FitChange(string Heard, string Write, int Ordinal, int Total);

/// <summary>
/// Rewrites transcribed text using the dictionary's correction pairs.
///
/// Mirrors <c>DictionaryCorrector.swift</c>, and is verified against
/// <c>shared/dictionary-test-vectors.json</c>. Three rules are load-bearing: the longest trigger
/// is applied first, a rule only matches whole words, and words an engine ran together
/// ("CloudCode", "cloud-code") still match.
/// </summary>
public sealed class DictionaryCorrector
{
    private readonly List<Rule> _rules = [];
    private readonly List<(Regex Regex, string Write, string Note)> _fitRules = [];

    /// <summary>Arabic words take attached letters in front, so those rules rebuild each match.</summary>
    private sealed record Rule(Regex Regex, string Write, string Trigger, bool Arabic);

    public DictionaryCorrector(IEnumerable<DictionaryEntry> entries)
    {
        var corrections = entries
            .Where(e => e.IsEnabled && e.EntryKind == DictionaryEntry.Kind.Correction)
            .Where(e => e.Hear.Trim().Length > 0)
            .OrderByDescending(e => e.Hear.Length)
            .ToList();

        foreach (var entry in corrections)
        {
            if (entry.OnlyWhenFits)
            {
                if (MakeRegex(entry.Hear) is { } fit) _fitRules.Add((fit, entry.Write, entry.Note));
                continue;
            }
            var arabic = IsArabic(entry.Hear);
            var regex = arabic ? MakeArabicRegex(entry.Hear, entry.Write) : MakeRegex(entry.Hear);
            if (regex is not null) _rules.Add(new Rule(regex, entry.Write, entry.Hear, arabic));
        }
    }

    public bool IsEmpty => _rules.Count == 0;

    /// <summary>
    /// Applies every rule in order.
    /// </summary>
    /// <param name="text">What the engine heard.</param>
    /// <param name="skipping">Correct spellings already written by an earlier pass, so a second
    /// pass can't expand them again ("Claude" → "Claude Code" → "Claude Code Code").</param>
    /// <returns>The rewritten text, plus one <see cref="AppliedCorrection"/> per rule that fired.</returns>
    public (string Text, IReadOnlyList<AppliedCorrection> Applied) Apply(
        string text, IReadOnlySet<string>? skipping = null)
    {
        if (_rules.Count == 0 || text.Length == 0) return (text, []);

        var result = text.Normalize(NormalizationForm.FormC);
        var applied = new List<AppliedCorrection>();

        foreach (var rule in _rules)
        {
            if (skipping?.Contains(rule.Write) == true) continue;
            var matches = rule.Regex.Matches(result);
            if (matches.Count == 0) continue;

            // What the engine actually produced, not the rule's trigger.
            var heard = matches[0].Value;

            result = rule.Regex.Replace(result, match => rule.Arabic
                ? Attach(match.Groups[1].Value, rule.Write)
                : rule.Write);

            applied.Add(new AppliedCorrection(heard, rule.Write, matches.Count));
        }

        return (result, applied);
    }

    private static Regex? MakeRegex(string trigger)
    {
        var parts = trigger
            .Normalize(NormalizationForm.FormC)
            .Trim()
            .Split(new[] { ' ', '-', '\t' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(Regex.Escape)
            .ToArray();

        if (parts.Length == 0) return null;

        var body = string.Join(@"[\s\-]*", parts);
        return new Regex($@"(?<![\p{{L}}\p{{N}}]){body}(?![\p{{L}}\p{{N}}])", RegexOptions.IgnoreCase);
    }

    // MARK: - Arabic

    private static bool IsArabic(string text) => text.Any(c => c is >= '\u0621' and <= '\u064A');

    /// <summary>
    /// Like <see cref="MakeRegex"/>, but أ, إ, آ and ا count as one letter, and the letters
    /// Arabic attaches to the front of a word (و، ف، ب، ك، ل، ال) may precede it; they are
    /// captured so they can be kept. The shorter the word, the fewer are allowed: ك + بير spells
    /// the ordinary word كبير. A word heard with its article ("الجيرا" for "Jira") is matched as
    /// the word itself.
    /// </summary>
    private static Regex? MakeArabicRegex(string trigger, string write)
    {
        var words = trigger
            .Normalize(NormalizationForm.FormC)
            .Split(new[] { ' ', '-', '\t', '\n' }, StringSplitOptions.RemoveEmptyEntries);
        if (words.Length == 0) return null;
        var hasArticle = StartsWithArticle(words[0], write);
        if (hasArticle) words[0] = words[0][2..];

        var body = string.Join(@"[\s\-]*", words.Select(w => Regex.Replace(Regex.Escape(w), "[اأإآ]", "[اأإآ]")));

        const string article = "[وف]?(?:[بك]?ال|لل)";
        var length = words.Sum(w => w.Length);
        var prefix = length switch
        {
            < 3 => "",
            3 => hasArticle ? article : $"{article}|و",
            _ => $"{article}|[وف]?[بكل]|[وف]",
        };
        var group = prefix.Length == 0 ? "()" : $"({prefix}){(hasArticle && length == 3 ? "" : "?")}";
        return new Regex($@"(?<![\p{{L}}\p{{N}}]){group}{body}(?![\p{{L}}\p{{N}}])", RegexOptions.IgnoreCase);
    }

    /// <summary>
    /// Whether the "ال" of a heard word is the article, not the word's own sound: "Alexa" is
    /// heard as "اليكسا".
    /// </summary>
    private static bool StartsWithArticle(string word, string write) =>
        word.StartsWith("ال", StringComparison.Ordinal) && word.Length >= 5 && !IsArabic(write)
        && !Regex.IsMatch(write, "^[aeiou]l", RegexOptions.IgnoreCase);

    /// <summary>"ال" + "Jira" is written "الـJira". A lone و or ف stands apart from an English word.</summary>
    private static string Attach(string prefix, string write)
    {
        if (prefix.Length == 0) return write;
        if (!IsArabic(write)) return prefix + (prefix is "و" or "ف" ? " " : "ـ") + write;
        // Don't write the article twice.
        if (write.StartsWith("ال", StringComparison.Ordinal)
            && (prefix.EndsWith("ال", StringComparison.Ordinal) || prefix.EndsWith("لل", StringComparison.Ordinal)))
        {
            return prefix + write[2..];
        }
        return prefix + write;
    }

    // MARK: - "When it fits"

    /// <summary>Every place a "When it fits" rule matches, in reading order, longest rule winning overlaps.</summary>
    public IReadOnlyList<FitCandidate> FitCandidates(string text)
    {
        text = text.Normalize(NormalizationForm.FormC);
        var found = new List<FitCandidate>();
        char[] ends = ['.', '?', '!', '\n'];

        foreach (var rule in _fitRules)
        {
            foreach (Match match in rule.Regex.Matches(text))
            {
                var (at, length) = (match.Index, match.Length);
                if (found.Any(f => at < f.Index + f.Length && f.Index < at + length)) continue;
                var heard = match.Value;
                // Already written the right way.
                if (heard == rule.Write) continue;

                // The sentence around the match, capped so a long unpunctuated dictation stays small.
                var start = at == 0 ? 0 : text.LastIndexOfAny(ends, at - 1) + 1;
                var after = text.IndexOfAny(ends, at + length);
                var end = after < 0 ? text.Length : after + 1;
                start = Math.Max(start, at - 150);
                end = Math.Min(end, at + length + 150);

                var head = text[start..at];
                var tail = text[(at + length)..end];
                found.Add(new FitCandidate(at, length, heard, rule.Write, rule.Note,
                    (head + heard + tail).Trim(), (head + rule.Write + tail).Trim()));
            }
        }
        return found.OrderBy(f => f.Index).ToList();
    }

    /// <summary>Makes the accepted replacements, which must come from <see cref="FitCandidates"/>.</summary>
    public static (string Text, IReadOnlyList<FitChange> Changes) Replacing(
        IEnumerable<FitCandidate> accepted, string text)
    {
        var result = new StringBuilder(text.Normalize(NormalizationForm.FormC));
        var ordered = accepted.OrderBy(c => c.Index).ToList();
        foreach (var c in Enumerable.Reverse(ordered)) result.Remove(c.Index, c.Length).Insert(c.Index, c.Write);

        var output = result.ToString();
        var shift = 0;
        var changes = new List<FitChange>();
        foreach (var c in ordered)
        {
            var location = c.Index + shift;
            shift += c.Write.Length - c.Length;
            var matches = Occurrences(c.Write, output);
            var ordinal = matches.FindIndex(m => m.Index == location);
            changes.Add(new FitChange(c.Heard, c.Write, Math.Max(ordinal, 0), matches.Count));
        }
        return (output, changes);
    }

    /// <summary>
    /// The text with the changes taken back, or null if it can't be said which words were
    /// changed (cleanup removed or added one in the meantime).
    /// </summary>
    public static string? Reverting(IReadOnlyList<FitChange> changes, string text)
    {
        var edits = new List<(int Index, int Length, string Heard)>();
        foreach (var group in changes.GroupBy(c => c.Write))
        {
            var matches = Occurrences(group.Key, text);
            var items = group.ToList();
            if (matches.Count == items[0].Total)
            {
                edits.AddRange(items.Where(c => c.Ordinal < matches.Count)
                    .Select(c => (matches[c.Ordinal].Index, matches[c.Ordinal].Length, c.Heard)));
            }
            else if (matches.Count == items.Count)
            {
                edits.AddRange(matches.Zip(items, (m, c) => (m.Index, m.Length, c.Heard)));
            }
            else
            {
                return null;
            }
        }
        var result = new StringBuilder(text);
        foreach (var edit in edits.OrderByDescending(e => e.Index))
        {
            result.Remove(edit.Index, edit.Length).Insert(edit.Index, edit.Heard);
        }
        return result.ToString();
    }

    private static List<Match> Occurrences(string word, string text) =>
        MakeRegex(word)?.Matches(text).ToList() ?? [];
}

/// <summary>Engine biasing.</summary>
public static class DictionaryBiasing
{
    /// <summary>
    /// Kept deliberately short: these models drift when given a long context list, and on quiet
    /// audio start inventing text from the vocabulary they were primed with.
    /// </summary>
    public const int BiasLimit = 40;

    /// <returns>Term words and the write side of corrections, capped at <see cref="BiasLimit"/>.</returns>
    public static IReadOnlyList<string> BiasPhrases(IEnumerable<DictionaryEntry> entries)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var phrases = new List<string>();

        foreach (var entry in entries.Where(e => e.IsEnabled))
        {
            var phrase = entry.Write.Trim();
            if (phrase.Length == 0 || !seen.Add(phrase.ToLowerInvariant())) continue;
            phrases.Add(phrase);
            if (phrases.Count == BiasLimit) break;
        }

        return phrases;
    }
}
