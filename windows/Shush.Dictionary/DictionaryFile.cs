using System.Globalization;
using System.Text;

namespace Shush.Dictionary;

/// <summary>
/// The plain-text file the dictionary lives in, the same on the Mac and on Windows:
///
/// <code>
/// Anthropic
/// cloud code -&gt; Claude Code
/// # off: whisper flow -&gt; Wispr Flow
/// # note: our AI tool
/// # fits: boss -&gt; BAUS
/// </code>
/// </summary>
public static class DictionaryFile
{
    private const string Header =
        "# Shush dictionary\n" +
        "#\n" +
        "#   Anthropic                 a term — the engine is told this word exists\n" +
        "#   cloud code -> Claude Code a correction — when you hear X, write Y\n" +
        "#   # off: some rule -> Rule  a disabled entry\n" +
        "#   # note: our AI tool       what the entry below it means\n" +
        "#   # fits: boss -> BAUS      only when the sentence calls for it\n" +
        "#\n" +
        "# Edit this file directly if you like; the app picks up changes immediately.\n\n";

    public static string Write(IEnumerable<DictionaryEntry> entries) =>
        Header + string.Join("\n", entries.Select(e => e.FileLine)) + "\n";

    public static List<DictionaryEntry> Parse(string text)
    {
        var result = new List<DictionaryEntry>();
        // Set by a "# note:" line, taken by the entry on the next line.
        var pendingNote = "";
        foreach (var rawLine in text.Split('\n'))
        {
            var line = rawLine.Trim().TrimStart('\uFEFF');
            if (line.Length == 0) continue;

            var isEnabled = true;
            var onlyWhenFits = false;
            if (line.StartsWith('#'))
            {
                var stripped = line[1..].Trim();
                if (stripped.StartsWith("note:", StringComparison.OrdinalIgnoreCase))
                {
                    pendingNote = stripped[5..].Trim();
                    continue;
                }
                if (stripped.StartsWith("fits:", StringComparison.OrdinalIgnoreCase))
                {
                    onlyWhenFits = true;
                    stripped = stripped[5..].Trim();
                }
                if (stripped.StartsWith("off:", StringComparison.OrdinalIgnoreCase))
                {
                    line = stripped[4..].Trim();
                    isEnabled = false;
                }
                else if (onlyWhenFits) line = stripped;
                else continue;
                if (line.Length == 0) continue;
            }

            var note = pendingNote;
            pendingNote = "";

            var arrow = line.IndexOf("->", StringComparison.Ordinal);
            if (arrow >= 0)
            {
                var hear = line[..arrow].Trim();
                var write = line[(arrow + 2)..].Trim();
                if (hear.Length == 0 || write.Length == 0) continue;
                result.Add(DictionaryEntry.Correction(hear, write) with
                {
                    IsEnabled = isEnabled, Note = note, OnlyWhenFits = onlyWhenFits,
                });
                continue;
            }

            // "When it fits" only means something for a correction.
            if (!onlyWhenFits) result.Add(DictionaryEntry.Term(line) with { IsEnabled = isEnabled, Note = note });
        }
        return result;
    }

    /// <summary>
    /// Combines two copies when both changed since they last agreed. <paramref name="local"/>
    /// wins on a rule both have, and a rule only one side has is kept: losing a rule silently is
    /// worse than keeping a stale one.
    /// </summary>
    public static List<DictionaryEntry> Union(
        IReadOnlyList<DictionaryEntry> local, IReadOnlyList<DictionaryEntry> remote)
    {
        var seen = local.Select(MergeKey).ToHashSet();
        var remoteNotes = new Dictionary<string, string>();
        foreach (var entry in remote.Where(e => e.Note.Length > 0)) remoteNotes.TryAdd(MergeKey(entry), entry.Note);
        var kept = local.Select(entry => entry.Note.Length == 0
            ? entry with { Note = remoteNotes.GetValueOrDefault(MergeKey(entry), "") }
            : entry);
        return kept.Concat(remote.Where(e => seen.Add(MergeKey(e)))).ToList();
    }

    private static string MergeKey(DictionaryEntry entry) =>
        Fold(entry.EntryKind == DictionaryEntry.Kind.Correction ? $"c:{entry.Hear}" : $"t:{entry.Write}").Trim();

    /// <summary>Lowercase without diacritics, for comparing.</summary>
    internal static string Fold(string text)
    {
        var decomposed = text.Normalize(NormalizationForm.FormD);
        var kept = decomposed.Where(c => CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark);
        return new string(kept.ToArray()).Normalize(NormalizationForm.FormC).ToLowerInvariant();
    }
}
