using System.Text;

namespace Shush.Dictionary;

/// <summary>Which words of a rewrite are new, so a preview can highlight them.</summary>
public static class WordDiff
{
    /// <summary>A word with the spaces and line breaks that follow it.</summary>
    public sealed record Word(string Text, bool IsNew);

    public static IReadOnlyList<Word> Marking(string rewritten, string original)
    {
        var fresh = Pieces(rewritten);
        var old = Pieces(original).Select(p => p.Trim()).ToList();
        var now = fresh.Select(p => p.Trim()).ToList();

        // Longest common subsequence: words outside it are the new ones.
        var common = new int[old.Count + 1, now.Count + 1];
        for (var i = old.Count - 1; i >= 0; i--)
        for (var j = now.Count - 1; j >= 0; j--)
        {
            common[i, j] = old[i] == now[j]
                ? common[i + 1, j + 1] + 1
                : Math.Max(common[i + 1, j], common[i, j + 1]);
        }

        var kept = new bool[now.Count];
        for (int i = 0, j = 0; i < old.Count && j < now.Count;)
        {
            if (old[i] == now[j]) { kept[j] = true; i++; j++; }
            else if (common[i + 1, j] >= common[i, j + 1]) i++;
            else j++;
        }
        return fresh.Select((text, j) => new Word(text, !kept[j])).ToList();
    }

    /// <summary>Words keeping their trailing white space, so joining them gives the text back.</summary>
    private static List<string> Pieces(string text)
    {
        var result = new List<string>();
        var current = new StringBuilder();
        var inSpace = false;
        foreach (var c in text)
        {
            if (inSpace && !char.IsWhiteSpace(c))
            {
                result.Add(current.ToString());
                current.Clear();
            }
            inSpace = char.IsWhiteSpace(c);
            current.Append(c);
        }
        if (current.Length > 0) result.Add(current.ToString());
        return result;
    }
}
