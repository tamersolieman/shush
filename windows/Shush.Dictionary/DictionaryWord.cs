namespace Shush.Dictionary;

/// <summary>
/// One word as the user thinks of it: the right spelling, every way it has been misheard, and a
/// note. The file keeps one line per mishearing; this groups those lines.
/// </summary>
public sealed record DictionaryWord(string Write)
{
    public List<string> Mishearings { get; init; } = [];
    public string Note { get; init; } = "";
    public bool IsEnabled { get; init; } = true;

    /// <summary>The mishearings (lowercased) replaced only "When it fits". The rest are "Always".</summary>
    public HashSet<string> WhenItFits { get; init; } = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Groups entries by their correct spelling, keeping the order words first appear in.</summary>
    public static List<DictionaryWord> Group(IEnumerable<DictionaryEntry> entries)
    {
        var order = new List<string>();
        var words = new Dictionary<string, DictionaryWord>(StringComparer.Ordinal);
        foreach (var entry in entries)
        {
            if (!words.TryGetValue(entry.Write, out var word))
            {
                order.Add(entry.Write);
                word = new DictionaryWord(entry.Write) { IsEnabled = false };
            }
            if (entry.EntryKind == DictionaryEntry.Kind.Correction)
            {
                word.Mishearings.Add(entry.Hear);
                if (entry.OnlyWhenFits) word.WhenItFits.Add(entry.Hear.ToLowerInvariant());
            }
            words[entry.Write] = word with
            {
                Note = word.Note.Length == 0 ? entry.Note : word.Note,
                IsEnabled = word.IsEnabled || entry.IsEnabled,
            };
        }
        return order.Select(write => words[write]).ToList();
    }

    /// <summary>The lines this word is stored as: one per mishearing, or a bare term if there are none.</summary>
    public IReadOnlyList<DictionaryEntry> Entries()
    {
        var write = Write.Trim();
        var note = Note.Trim();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var heard = Mishearings.Select(m => m.Trim()).Where(m => m.Length > 0 && seen.Add(m)).ToList();
        if (heard.Count == 0) return [DictionaryEntry.Term(write) with { IsEnabled = IsEnabled, Note = note }];
        return heard.Select(hear => DictionaryEntry.Correction(hear, write) with
        {
            IsEnabled = IsEnabled,
            Note = note,
            OnlyWhenFits = WhenItFits.Contains(hear),
        }).ToList();
    }

    /// <summary>
    /// <paramref name="entries"/> with the word called <paramref name="original"/> (if any)
    /// replaced by <paramref name="word"/>, in the same place. A word that already has the new
    /// spelling is folded in, so none of its mishearings are lost.
    /// </summary>
    public static List<DictionaryEntry> Saving(
        DictionaryWord word, string? original, IReadOnlyList<DictionaryEntry> entries)
    {
        var write = word.Write.Trim();
        var mishearings = word.Mishearings.ToList();
        var fits = new HashSet<string>(word.WhenItFits, StringComparer.OrdinalIgnoreCase);
        var note = word.Note;
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { write };
        if (original is not null) names.Add(original);

        // The word being saved decides the mode of any mishearing it also lists.
        var listed = word.Mishearings.Select(m => m.Trim()).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var existing in Group(entries)
            .Where(w => string.Equals(w.Write, write, StringComparison.OrdinalIgnoreCase) && w.Write != original))
        {
            fits.UnionWith(existing.WhenItFits.Where(m => !listed.Contains(m)));
            mishearings.AddRange(existing.Mishearings);
            if (note.Length == 0) note = existing.Note;
        }

        var merged = word with { Write = write, Mishearings = mishearings, WhenItFits = fits, Note = note };
        var position = 0;
        for (var i = 0; i < entries.Count; i++)
        {
            if (names.Contains(entries[i].Write)) { position = i; break; }
        }
        var result = entries.Where(e => !names.Contains(e.Write)).ToList();
        result.InsertRange(Math.Min(position, result.Count), merged.Entries());
        return result;
    }
}
