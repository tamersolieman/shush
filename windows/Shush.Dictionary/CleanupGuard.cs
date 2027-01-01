namespace Shush.Dictionary;

/// <summary>
/// Rejects a model's cleanup that isn't recognizably the dictated text: a model asked to clean
/// "what is the capital of france" may answer it, and that would be typed into the document.
/// The load-bearing check is new content words, not length. Mirrors
/// <c>isPlausibleCleanup</c> in <c>FoundationModelFormatter.swift</c>.
/// </summary>
public static class CleanupGuard
{
    public static bool IsPlausible(string original, string cleaned, bool polish = false)
    {
        if (cleaned.Length == 0) return false;
        var spokenTokens = ContentWords(original);
        var cleanedTokens = ContentWords(cleaned);
        if (spokenTokens.Count == 0) return false;

        var vocabulary = spokenTokens.ToHashSet();
        if (cleanedTokens.Any(w => !vocabulary.Contains(w) && !(polish && IsGrammaticalRepair(w, vocabulary)))) return false;
        if (LosesQuestion(original, cleaned) || LosesHedge(original, cleaned)) return false;

        // Length is measured with fillers discounted on both sides.
        var spoken = SpokenWordCount(original);
        if (spoken > 0)
        {
            var ratio = (double)SpokenWordCount(cleaned) / spoken;
            if (ratio < 0.35 || ratio > 1.5) return false;
        }

        var lowered = cleaned.ToLowerInvariant();
        return !Tells.Any(t => lowered.StartsWith(t, StringComparison.Ordinal));
    }

    private static readonly string[] Tells =
    [
        "here's the cleaned", "here is the cleaned", "cleaned transcript",
        "sure,", "certainly,", "i cannot", "i can't", "as an ai",
    ];

    /// <summary>Polish may inflect or add function words, but never a new content word.</summary>
    private static bool IsGrammaticalRepair(string word, HashSet<string> vocabulary) =>
        GrammarWords.Contains(word)
        || (word.Length >= 3 && vocabulary.Any(v => v.StartsWith(word[..3], StringComparison.Ordinal)));

    private static bool LosesHedge(string original, string cleaned)
    {
        var lowered = original.ToLowerInvariant();
        string[] cues = ["sorry", "actually", "no wait", "no, wait", "i mean"];
        if (cues.Any(lowered.Contains)) return false;
        var kept = ContentWords(cleaned).ToHashSet();
        return ContentWords(original).Any(w => Hedges.Contains(w) && !kept.Contains(w));
    }

    private static bool LosesQuestion(string original, string cleaned) =>
        !cleaned.Contains('?') && !cleaned.Contains('\u061F')
        && (original.Contains('?') || OpensWithQuestion(original));

    private static bool OpensWithQuestion(string text)
    {
        var words = Words(text).SkipWhile(QuestionLeadIns.Contains).ToList();
        if (words.Count == 0) return false;
        if (QuestionWords.Contains(words[0])) return true;
        // "can you", "is it". "do the dishes" is an instruction, so the subject is required.
        return InvertingVerbs.Contains(words[0]) && words.Count > 1 && QuestionSubjects.Contains(words[1]);
    }

    private static List<string> Words(string text) =>
        new string(text.ToLowerInvariant().Select(c => char.IsLetterOrDigit(c) ? c : ' ').ToArray())
            .Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).ToList();

    private static List<string> ContentWords(string text) =>
        Words(text).Where(w => !StopWords.Contains(w)).Select(w => NumberWords.GetValueOrDefault(w, w)).ToList();

    private static int SpokenWordCount(string text) => ContentWords(text).Count(w => !FillerWords.Contains(w));

    private static readonly Dictionary<string, string> NumberWords = new()
    {
        ["zero"] = "0", ["one"] = "1", ["two"] = "2", ["three"] = "3", ["four"] = "4", ["five"] = "5", ["six"] = "6", ["seven"] = "7", ["eight"] = "8", ["nine"] = "9", ["ten"] = "10", ["eleven"] = "11", ["twelve"] = "12",
    };

    private static readonly HashSet<string> GrammarWords =
    [
        "i", "me", "we", "us", "you", "he", "him", "she", "her", "it", "they", "them", "is", "are", "was", "were", "am", "be", "been", "being", "have", "has", "had", "do", "does", "did", "will", "would", "don", "doesn", "didn", "isn", "aren", "wasn", "weren", "hasn", "haven", "hadn", "won", "wouldn", "couldn", "shouldn", "to", "of", "in", "on", "at", "for", "with", "by", "from", "as", "into", "onto", "about", "over", "after", "before", "than", "if", "when", "while", "because", "not", "that", "this", "these", "those", "my", "our", "your", "his", "its", "their", "going", "want", "went", "bought", "got", "gone", "ran", "saw", "took", "made", "came", "said", "gave",
    ];

    private static readonly HashSet<string> Hedges =
    [
        "think", "believe", "guess", "suppose", "maybe", "perhaps", "probably", "never",
    ];

    private static readonly HashSet<string> QuestionWords =
    [
        "what", "who", "whom", "whose", "where", "why", "how", "which",
    ];

    private static readonly HashSet<string> InvertingVerbs =
    [
        "is", "are", "am", "was", "were", "do", "does", "did", "can", "could", "will", "would", "should", "shall", "may", "might", "have", "has", "had",
    ];

    private static readonly HashSet<string> QuestionSubjects =
    [
        "i", "you", "we", "they", "he", "she", "it", "there",
    ];

    private static readonly HashSet<string> QuestionLeadIns =
    [
        "um", "uh", "erm", "uhm", "hmm", "so", "okay", "ok", "well", "and", "but", "hey", "now", "then",
    ];

    private static readonly HashSet<string> StopWords =
    [
        "a", "an", "the", "and", "or", "but", "so", "then", "s", "t", "re", "ll", "ve", "d", "m",
    ];

    private static readonly HashSet<string> FillerWords =
    [
        "um", "uh", "erm", "uhm", "hmm", "mhm", "like", "basically", "actually", "literally", "just", "really", "okay", "ok", "well", "right", "anyway", "i", "mean", "you", "know", "kind", "sort", "of", "stuff", "thing", "things", "sorry",
    ];
}
