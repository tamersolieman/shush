namespace Shush.Dictionary;

/// <summary>A transcript split into words, so a run of them can be picked and replaced.</summary>
public sealed class TranscriptWords
{
    private readonly List<(int Start, int End)> _ranges = [];

    public TranscriptWords(string text)
    {
        Text = text;
        var start = 0;
        for (var i = 0; i <= text.Length; i++)
        {
            if (i < text.Length && !char.IsWhiteSpace(text[i])) continue;
            var (first, last) = (start, i - 1);
            while (first <= last && !IsWord(text[first])) first++;
            while (last >= first && !IsWord(text[last])) last--;
            if (first <= last) _ranges.Add((first, last + 1));
            start = i + 1;
        }
        Words = _ranges.Select(r => text[r.Start..r.End]).ToList();
    }

    public string Text { get; }

    /// <summary>Each word without the punctuation around it.</summary>
    public IReadOnlyList<string> Words { get; }

    // Arabic vowel marks belong to the word they sit on.
    private static bool IsWord(char c) =>
        char.IsLetterOrDigit(c) || c is >= '\u064B' and <= '\u065F' or '\u0670';

    /// <summary>
    /// The selection after clicking word <paramref name="index"/>: a first click picks it, a
    /// click elsewhere stretches the selection to it, and a click inside starts again there.
    /// </summary>
    public static (int First, int Last)? Selection((int First, int Last)? current, int index)
    {
        if (current is not { } c) return (index, index);
        if (c.First == index && c.Last == index) return null;
        if (index >= c.First && index <= c.Last) return (index, index);
        return (Math.Min(c.First, index), Math.Max(c.Last, index));
    }

    public string Phrase(int first, int last) =>
        string.Join(' ', Words.Skip(first).Take(last - first + 1));

    /// <summary>The transcript with the picked words replaced. Punctuation around them stays.</summary>
    public string Replacing(int first, int last, string replacement) =>
        Text[.._ranges[first].Start] + replacement + Text[_ranges[last].End..];
}
