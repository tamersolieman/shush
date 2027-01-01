namespace Shush.Dictionary;

/// <summary>
/// The edits behind the snippet editor's formatting buttons. Snippets are plain text holding
/// Markdown, typed as it is, so formatting just inserts symbols around the selection.
/// </summary>
public static class SnippetFormat
{
    public enum Style { Bold, Italic, BulletList, NumberedList, Link }

    public sealed record Edit(string Text, int Start, int End);

    public static Edit Apply(Style style, string text, int start, int end)
    {
        start = Math.Clamp(start, 0, text.Length);
        end = Math.Clamp(end, start, text.Length);
        return style switch
        {
            Style.Bold => Wrap(text, start, end, "**"),
            // "_" so it can never be confused with the "**" of bold.
            Style.Italic => Wrap(text, start, end, "_"),
            Style.BulletList => List(text, start, end, false),
            Style.NumberedList => List(text, start, end, true),
            _ => Link(text, start, end),
        };
    }

    private static Edit Wrap(string text, int start, int end, string marker)
    {
        var width = marker.Length;
        var wrapped = start >= width && end + width <= text.Length
            && text.Substring(start - width, width) == marker && text.Substring(end, width) == marker;
        if (wrapped)
        {
            var bare = text.Remove(end, width).Remove(start - width, width);
            return new Edit(bare, start - width, end - width);
        }
        return new Edit(text.Insert(end, marker).Insert(start, marker), start + width, end + width);
    }

    private static Edit Link(string text, int start, int end)
    {
        var selected = text[start..end];
        string markdown;
        int from, to;
        if (selected.StartsWith("http://", StringComparison.Ordinal)
            || selected.StartsWith("https://", StringComparison.Ordinal))
        {
            (markdown, from, to) = ($"[text]({selected})", 1, 5);
        }
        else
        {
            var label = selected.Length == 0 ? "text" : selected;
            markdown = $"[{label}](url)";
            (from, to) = selected.Length == 0 ? (1, 5) : (label.Length + 3, label.Length + 6);
        }
        return new Edit(text[..start] + markdown + text[end..], start + from, start + to);
    }

    /// <summary>Prefixes every line the selection touches, or strips the prefixes when all already have them.</summary>
    private static Edit List(string text, int start, int end, bool numbered)
    {
        var lineStart = start;
        while (lineStart > 0 && text[lineStart - 1] != '\n') lineStart--;

        var lineEnd = end;
        if (start != end && lineEnd > lineStart && text[lineEnd - 1] == '\n') lineEnd--;
        else while (lineEnd < text.Length && text[lineEnd] != '\n') lineEnd++;

        var lines = text[lineStart..lineEnd].Split('\n');
        var single = lines.Length == 1;
        var considered = lines.Where(l => single || l.Trim().Length > 0).ToList();
        var removing = considered.Count > 0 && considered.All(l => Parse(l).Numbered == numbered);

        var counter = 1;
        var rewritten = string.Join("\n", lines.Select(line =>
        {
            if (!single && line.Trim().Length == 0) return line;
            var body = Parse(line).Body;
            if (removing) return body;
            return (numbered ? $"{counter++}. " : "- ") + body;
        }));

        var result = text[..lineStart] + rewritten + text[lineEnd..];
        var newEnd = lineStart + rewritten.Length;
        return new Edit(result, start == end ? newEnd : lineStart, newEnd);
    }

    private static (bool? Numbered, string Body) Parse(string line)
    {
        if (line.StartsWith("- ", StringComparison.Ordinal)) return (false, line[2..]);
        var digits = line.TakeWhile(char.IsAsciiDigit).Count();
        if (digits > 0 && line[digits..].StartsWith(". ", StringComparison.Ordinal)) return (true, line[(digits + 2)..]);
        return (null, line);
    }
}
