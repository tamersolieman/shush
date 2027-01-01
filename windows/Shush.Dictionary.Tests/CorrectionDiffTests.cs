using Shush.Dictionary;

namespace Shush.Dictionary.Tests;

/// <summary>Port of <c>CorrectionDiffTests.swift</c>.</summary>
public class CorrectionDiffTests
{
    [Fact(DisplayName = "identical strings are not a correction")]
    public void Identical() =>
        Assert.Null(CorrectionDiff.Detect("hello world", "hello world"));

    [Fact(DisplayName = "continued dictation (append) is not a correction")]
    public void PrefixAppend() =>
        Assert.Null(CorrectionDiff.Detect("cloud code", "cloud code is great"));

    [Fact(DisplayName = "pure insertion with nothing replaced is not a correction")]
    public void PureInsertion() =>
        Assert.Null(CorrectionDiff.Detect("the team", "the whole team"));

    [Fact(DisplayName = "pure deletion with nothing to map to is not a correction")]
    public void PureDeletion() =>
        Assert.Null(CorrectionDiff.Detect("the whole team", "the team"));

    [Fact(DisplayName = "whitespace/punctuation-only diff is not a correction")]
    public void PunctuationOnly() =>
        Assert.Null(CorrectionDiff.Detect("hello world", "hello, world"));

    [Fact(DisplayName = "an oversized word-count diff is rejected")]
    public void TooManyWords()
    {
        const string original = "cloud code is a great tool";
        const string current = "one two three four five six is a great tool";
        Assert.Null(CorrectionDiff.Detect(original, current));
    }

    [Fact(DisplayName = "an oversized character-length diff is rejected")]
    public void TooManyCharacters()
    {
        var longWord = new string('x', 41);
        Assert.Null(CorrectionDiff.Detect($"hello {longWord} there", "hello y there"));
    }

    [Fact(DisplayName = "a case-only correction is accepted")]
    public void CaseOnly()
    {
        var result = CorrectionDiff.Detect("I use claude daily", "I use Claude daily");
        Assert.Equal(new CorrectionDiff.Correction("claude", "Claude"), result);
    }

    [Fact(DisplayName = "a clean single-word substitution is accepted")]
    public void SingleWord()
    {
        var result = CorrectionDiff.Detect("I used cloud code yesterday", "I used Anthropic yesterday");
        Assert.Equal(new CorrectionDiff.Correction("cloud code", "Anthropic"), result);
    }

    [Fact(DisplayName = "a clean short-phrase substitution is accepted")]
    public void ShortPhrase()
    {
        var result = CorrectionDiff.Detect("I used cloud code yesterday", "I used Claude Code yesterday");
        Assert.Equal(new CorrectionDiff.Correction("cloud code", "Claude Code"), result);
    }
}
