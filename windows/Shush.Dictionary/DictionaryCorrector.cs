using System.Text;
using System.Text.RegularExpressions;

namespace Shush.Dictionary;

/// <summary>
/// One correction that actually fired, kept so history can show whether the dictionary is
/// earning its place.
/// </summary>
public sealed record AppliedCorrection(string From, string To, int Count);

/// <summary>
/// Rewrites transcribed text using the dictionary's correction pairs.
///
/// This is the guaranteed half of the dictionary. Engine biasing is a nudge — it raises the
/// odds of the right word and promises nothing — so anything that must be correct has to be
/// fixed here, after the fact, deterministically.
///
/// Three rules, all load-bearing (mirrors the Swift <c>DictionaryCorrector</c> exactly — this
/// class is verified against <c>shared/dictionary-test-vectors.json</c>, the contract shared
/// with the macOS implementation):
///
/// <b>Longest match first.</b> "Claude Code" is applied before "Claude", so the longer rule
/// isn't pre-empted by a shorter one that overlaps it.
///
/// <b>Whole matches only.</b> Every pattern is fenced by word boundaries, so a rule for
/// "cloud code" can never touch "Cloudflare" or the ordinary word "cloud".
///
/// <b>Glued words still match.</b> Engines run words together — "CloudCode", "cloud-code" —
/// so the gap between the parts of a phrase is matched as *optional* whitespace or hyphens
/// rather than a literal space.
/// </summary>
public sealed class DictionaryCorrector
{
    private readonly List<Rule> _rules;

    private sealed record Rule(Regex Regex, string Replacement, string Trigger);

    public DictionaryCorrector(IEnumerable<DictionaryEntry> entries)
    {
        // Longest trigger first. Sorting by the trigger's length is what makes "Claude Code"
        // win over "Claude" — once the longer rule has rewritten the span, the shorter one no
        // longer sees the text it would have matched.
        var corrections = entries
            .Where(e => e.IsEnabled && e.EntryKind == DictionaryEntry.Kind.Correction)
            .Where(e => e.Hear.Trim().Length > 0)
            .OrderByDescending(e => e.Hear.Length)
            .ToList();

        _rules = [];
        foreach (var entry in corrections)
        {
            var regex = MakeRegex(entry.Hear);
            if (regex is null) continue;
            _rules.Add(new Rule(regex, entry.Write, entry.Hear));
        }
    }

    public bool IsEmpty => _rules.Count == 0;

    /// <summary>
    /// Applies every rule in order.
    /// </summary>
    /// <returns>The rewritten text, plus one <see cref="AppliedCorrection"/> per rule that fired.</returns>
    public (string Text, IReadOnlyList<AppliedCorrection> Applied) Apply(string text)
    {
        if (_rules.Count == 0 || text.Length == 0) return (text, []);

        // Normalize to NFC before matching. macOS hands back decomposed (NFC vs NFD) strings
        // in several places, and the Windows implementation must normalize identically — this
        // is part of the shared contract with the macOS side.
        var result = text.Normalize(NormalizationForm.FormC);
        var applied = new List<AppliedCorrection>();

        foreach (var rule in _rules)
        {
            var matches = rule.Regex.Matches(result);
            if (matches.Count == 0) continue;

            // Record what the engine actually produced, not the rule's trigger — seeing the
            // real mishearing is the point, and it can differ from the trigger in case or
            // spacing ("CloudCode" matched by "cloud code").
            var heard = matches[0].Value;

            result = rule.Regex.Replace(result, m => rule.Replacement);

            applied.Add(new AppliedCorrection(heard, rule.Replacement, matches.Count));
        }

        return (result, applied);
    }

    /// <summary>
    /// Builds the pattern for one trigger phrase.
    ///
    /// The parts are joined with <c>[\s\-]*</c> — zero or more spaces or hyphens — which is
    /// what catches "CloudCode" and "Cloud-Code" alongside the spaced form.
    ///
    /// The fences are lookarounds on letters and digits rather than <c>\b</c>. <c>\b</c> would
    /// treat a trailing hyphen or apostrophe as a boundary and let a rule bite into a longer
    /// word; requiring that no letter or digit sits on either side is the stricter guarantee,
    /// and it's what keeps "cloud code" off "Cloudflare".
    /// </summary>
    private static Regex? MakeRegex(string trigger)
    {
        // NFC here too, matching Apply — a trigger typed into the UI and a trigger read back
        // from the dictionary file can arrive in different normal forms.
        var parts = trigger
            .Normalize(NormalizationForm.FormC)
            .Trim()
            .Split([' ', '-', '\t'], StringSplitOptions.RemoveEmptyEntries)
            .Select(Regex.Escape)
            .ToArray();

        if (parts.Length == 0) return null;

        var body = string.Join(@"[\s\-]*", parts);
        var pattern = $@"(?<![\p{{L}}\p{{N}}]){body}(?![\p{{L}}\p{{N}}])";

        try
        {
            return new Regex(pattern, RegexOptions.IgnoreCase);
        }
        catch (ArgumentException)
        {
            return null;
        }
    }
}

/// <summary>Engine biasing.</summary>
public static class DictionaryBiasing
{
    /// <summary>
    /// The phrases to hand the speech engine as context before it transcribes.
    ///
    /// Kept deliberately short. These models drift when given a long context list — on quiet
    /// or ambiguous audio they start inventing text from the vocabulary they were primed with,
    /// which is a far worse failure than the misspelling it was meant to fix.
    /// </summary>
    public const int BiasLimit = 40;

    /// <returns>
    /// The correct spellings — Term words and the write side of corrections — most recently
    /// useful first, capped at <see cref="BiasLimit"/>.
    /// </returns>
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
