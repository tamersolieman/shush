namespace Shush.Dictionary;

/// <summary>
/// Detects "you just hand-corrected what Shush typed" from two snapshots of a text field —
/// what Shush injected, and what the field holds after the user's edit — and if so, what
/// dictionary rule that edit implies.
///
/// Prefix/suffix trimming rather than a general diff: a real correction is a single
/// contiguous span swapped in place (select the wrong word, retype it), and this finds
/// exactly that span in O(n) with no dependency. It deliberately does not attempt to handle
/// two separate edits in one pass — those fail the word-count bound below instead, which is
/// an acceptable, honest limitation rather than something worth a real diff algorithm for.
/// </summary>
public static class CorrectionDiff
{
    public sealed record Correction(string Hear, string Write);

    private const int MaxWords = 4;
    private const int MaxCharacters = 40;

    /// <summary>
    /// Word-level trim, not character-level: a character-level common-suffix scan can eat
    /// into the very word that changed whenever it shares letters with itself case-shifted
    /// ("claude" → "Claude" share "laude"), leaving a bogus single-letter diff. Aligning on
    /// whitespace boundaries keeps the trimmed span a whole word or phrase.
    /// </summary>
    public static Correction? Detect(string original, string current)
    {
        // The user kept dictating/typing past the injected text — an append, not a
        // correction. Also covers current == original (no edit at all).
        if (current == original || current.StartsWith(original, StringComparison.Ordinal)) return null;

        var originalWords = Words(original);
        var currentWords = Words(current);

        var prefix = 0;
        var maxPrefix = Math.Min(originalWords.Count, currentWords.Count);
        while (prefix < maxPrefix && originalWords[prefix] == currentWords[prefix]) prefix++;

        var suffix = 0;
        var maxSuffix = maxPrefix - prefix;
        while (suffix < maxSuffix &&
               originalWords[originalWords.Count - 1 - suffix] == currentWords[currentWords.Count - 1 - suffix])
        {
            suffix++;
        }

        var removedWords = originalWords.Skip(prefix).Take(originalWords.Count - suffix - prefix).ToList();
        var insertedWords = currentWords.Skip(prefix).Take(currentWords.Count - suffix - prefix).ToList();

        // Pure insertion (nothing replaced) or pure deletion (nothing to map to) — neither is
        // a substitution.
        if (removedWords.Count == 0 || insertedWords.Count == 0) return null;
        if (removedWords.Count > MaxWords || insertedWords.Count > MaxWords) return null;

        var removed = string.Join(" ", removedWords);
        var inserted = string.Join(" ", insertedWords);
        if (removed.Length > MaxCharacters || inserted.Length > MaxCharacters) return null;

        // Same letters, different punctuation/whitespace only ("world" → "world.") isn't a
        // correction worth learning. Case is preserved through this check on purpose — a
        // case-only fix ("claude" → "Claude") is a legitimate correction.
        var removedAlnum = LettersAndDigits(removed);
        var insertedAlnum = LettersAndDigits(inserted);
        if (removedAlnum == insertedAlnum) return null;
        if (removedAlnum.Length == 0) return null;

        return new Correction(removed, inserted);
    }

    private static List<string> Words(string text) =>
        text.Split(new[] { ' ', '\n', '\t' }, StringSplitOptions.RemoveEmptyEntries).ToList();

    private static string LettersAndDigits(string text) =>
        new(text.Where(char.IsLetterOrDigit).ToArray());
}
