using System.Text.RegularExpressions;

namespace Shush.Dictionary;

/// <summary>
/// Deterministic cleanup of dictated English: fillers, stutters, spoken punctuation, spacing,
/// capitals and a closing full stop. Mirrors <c>RuleBasedFormatter</c> in <c>TextFormatter.swift</c>.
/// </summary>
public static class RuleBasedCleanup
{
    /// <summary>Longest first, so "uh-huh" matches before "uh".</summary>
    private static readonly string[] Fillers = ["uh-huh", "um", "uh", "erm", "uhm", "hmm", "mhm"];

    /// <summary>Words collapsed when repeated. Expressive doubles ("bye bye", "had had") are left out.</summary>
    private const string Stutters = "the|a|an|i|we|you|to|of|in|it|is|and|or|but|should|can|will";

    private static readonly (string Phrase, string Replacement)[] SpokenPunctuation =
    [
        ("new paragraph", "\n\n"), ("new line", "\n"), ("open paren", " ("), ("close paren", ") "),
    ];

    public static string Format(string raw, bool removeFillerWords = true)
    {
        var text = raw.Trim();
        if (text.Length == 0) return text;

        if (removeFillerWords)
        {
            text = StripFillers(text);
            string before;
            do
            {
                before = text;
                text = Regex.Replace(text, $@"(?<![\w'])({Stutters})[ \t]+\1(?![\w'])", "$1", RegexOptions.IgnoreCase);
            } while (text != before);
        }
        foreach (var (phrase, replacement) in SpokenPunctuation)
        {
            text = Regex.Replace(text, $@"\b{phrase}\b", replacement, RegexOptions.IgnoreCase);
        }
        text = Regex.Replace(text, @"[ \t]+", " ");
        text = Regex.Replace(text, @" +([,.!?;:])", "$1");
        text = Regex.Replace(text, @"\n{3,}", "\n\n").Trim();
        text = CleanOrphanCommas(text);
        text = CapitalizeSentences(text);
        return text.Length > 0 && char.IsLetterOrDigit(text[^1]) ? text + "." : text;
    }

    private static string StripFillers(string text)
    {
        foreach (var filler in Fillers)
        {
            var escaped = Regex.Escape(filler);
            // A filler ending the text takes the comma before it along.
            text = Regex.Replace(text, $@"[ \t]*,?[ \t]*(?<![\w'-]){escaped}(?![\w'-])[ \t,]*$", "", RegexOptions.IgnoreCase);
            text = Regex.Replace(text, $@"(?<![\w'-]){escaped}(?![\w'-]),?", "", RegexOptions.IgnoreCase);
        }
        return text;
    }

    private static string CleanOrphanCommas(string text)
    {
        text = Regex.Replace(text, @",(?:[ \t]*,)+", ",");
        text = Regex.Replace(text, @"(^|[.!?\n])[ \t]*,[ \t]*", "$1 ");
        text = Regex.Replace(text, @",[ \t]*([.!?])", "$1");
        return Regex.Replace(text, @"[ \t]+", " ").Trim();
    }

    private static string CapitalizeSentences(string text)
    {
        var chars = text.ToCharArray();
        var next = true;
        var ended = false;
        for (var i = 0; i < chars.Length; i++)
        {
            // A stop ends a sentence only before a space, so "google.com" and "v2.beta" stay.
            if (chars[i] == '\n' || (ended && char.IsWhiteSpace(chars[i]))) next = true;
            ended = chars[i] is '.' or '!' or '?';
            if (next && char.IsLetter(chars[i]))
            {
                chars[i] = char.ToUpperInvariant(chars[i]);
                next = false;
            }
        }
        return new string(chars);
    }
}
