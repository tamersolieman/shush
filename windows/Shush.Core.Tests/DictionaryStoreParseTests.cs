using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.Core.Tests;

/// <summary>
/// Exercises <see cref="DictionaryStore.Parse"/> — the plain-text dictionary file format
/// (mirrors <c>DictionaryStore.swift</c>'s <c>parse(_:)</c>) — independently of the
/// singleton's file-watching/live-instance behavior, which needs a real Windows filesystem.
/// </summary>
public class DictionaryStoreParseTests
{
    [Fact]
    public void ParsesTermLine()
    {
        var entries = DictionaryStore.Parse("Anthropic");
        Assert.Single(entries);
        Assert.Equal(DictionaryEntry.Kind.Term, entries[0].EntryKind);
        Assert.Equal("Anthropic", entries[0].Write);
        Assert.True(entries[0].IsEnabled);
    }

    [Fact]
    public void ParsesCorrectionLine()
    {
        var entries = DictionaryStore.Parse("cloud code -> Claude Code");
        Assert.Single(entries);
        Assert.Equal(DictionaryEntry.Kind.Correction, entries[0].EntryKind);
        Assert.Equal("cloud code", entries[0].Hear);
        Assert.Equal("Claude Code", entries[0].Write);
    }

    [Fact]
    public void ParsesDisabledEntry()
    {
        var entries = DictionaryStore.Parse("# off: whisper flow -> Wispr Flow");
        Assert.Single(entries);
        Assert.False(entries[0].IsEnabled);
        Assert.Equal("whisper flow", entries[0].Hear);
        Assert.Equal("Wispr Flow", entries[0].Write);
    }

    [Fact]
    public void IgnoresPlainComments()
    {
        var entries = DictionaryStore.Parse("# just a comment\nAnthropic");
        Assert.Single(entries);
        Assert.Equal("Anthropic", entries[0].Write);
    }

    [Fact]
    public void IgnoresBlankLines()
    {
        var entries = DictionaryStore.Parse("Anthropic\n\n\nVercel");
        Assert.Equal(2, entries.Count);
    }

    [Fact]
    public void RoundTripsThroughFileLine()
    {
        var entry = DictionaryEntry.Correction("cloud code", "Claude Code");
        var reparsed = DictionaryStore.Parse(entry.FileLine);
        Assert.Single(reparsed);
        Assert.Equal(entry.Hear, reparsed[0].Hear);
        Assert.Equal(entry.Write, reparsed[0].Write);
    }
}
