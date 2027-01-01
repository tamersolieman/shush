using Shush.Dictionary;
using Xunit;

namespace Shush.Dictionary.Tests;

/// <summary>The Mac's cases for Arabic matching, snippets, cleanup, words and "When it fits".</summary>
public class WritingTests
{
    private static readonly DictionaryCorrector Arabic = new(
    [
        DictionaryEntry.Correction("جيرا", "Jira"),
        DictionaryEntry.Correction("سبرنت", "sprint"),
        DictionaryEntry.Correction("بول ريكويست", "pull request"),
        DictionaryEntry.Correction("بير", "Jira"),
        DictionaryEntry.Correction("أجايل", "Agile"),
    ]);

    [Theory]
    [InlineData("افتح الجيرا", "افتح الـJira")]
    [InlineData("قبل السبرنت.", "قبل الـsprint.")]
    [InlineData("راجع البول ريكويست", "راجع الـpull request")]
    [InlineData("والسبرنت وبالسبرنت للسبرنت", "والـsprint وبالـsprint للـsprint")]
    [InlineData("وجيرا بجيرا", "و Jira بـJira")]
    [InlineData("فريق الاجايل", "فريق الـAgile")]
    [InlineData("إجايل", "Agile")]
    [InlineData("ده كبير", "ده كبير")]
    [InlineData("جيران", "جيران")]
    public void ArabicAttachedLetters(string input, string expected) =>
        Assert.Equal(expected, Arabic.Apply(input).Text);

    [Theory]
    [InlineData("اجتماع", "الاجتماع", "الاجتماع بالاجتماع", "الاجتماع بالاجتماع")]
    [InlineData("الجيرا", "Jira", "الجيرا جيرا بالجيرا للجيرا", "الـJira Jira بالـJira للـJira")]
    [InlineData("الباك", "back", "الباك باك", "الـback باك")]
    [InlineData("اليكسا", "Alexa", "افتح اليكسا", "افتح Alexa")]
    [InlineData("الكس", "Alex", "كلم الكس", "كلم Alex")]
    [InlineData("باك", "C:\\Users", "باك", "C:\\Users")]
    [InlineData("back", "C:$0", "back", "C:$0")]
    public void Replacements(string hear, string write, string input, string expected) =>
        Assert.Equal(expected, new DictionaryCorrector([DictionaryEntry.Correction(hear, write)]).Apply(input).Text);

    [Fact]
    public void SecondPassDoesNotExpandAWordTwice()
    {
        var corrector = new DictionaryCorrector([DictionaryEntry.Correction("Claude", "Claude Code")]);
        var first = corrector.Apply("ask Claude");
        var second = corrector.Apply(first.Text, first.Applied.Select(a => a.To).ToHashSet());
        Assert.Equal("ask Claude Code", second.Text);
    }

    private static readonly DictionaryEntry Page =
        DictionaryEntry.Correction("beige", "page") with { OnlyWhenFits = true };

    [Fact]
    public void WhenItFitsRulesWaitToBeJudged()
    {
        var corrector = new DictionaryCorrector([Page]);
        Assert.Equal("open the beige", corrector.Apply("open the beige").Text);

        var found = corrector.FitCandidates("Hi. Open the Beige now. The beige wall");
        Assert.Equal(["Beige", "beige"], found.Select(f => f.Heard));
        Assert.Equal("Open the Beige now.", found[0].Sentence);
        Assert.Equal("Open the page now.", found[0].Replaced);
        Assert.Equal("The beige wall", found[1].Sentence);
    }

    [Fact]
    public void AcceptedChangesCanBeTakenBack()
    {
        const string text = "the page says the beige is beige";
        var corrector = new DictionaryCorrector([Page]);
        var result = DictionaryCorrector.Replacing([corrector.FitCandidates(text)[0]], text);
        Assert.Equal("the page says the page is beige", result.Text);
        Assert.Equal("The page says the beige is beige.",
            DictionaryCorrector.Reverting(result.Changes, "The page says the page is beige."));
        Assert.Null(DictionaryCorrector.Reverting(result.Changes, "page, page, page, page"));
    }

    [Fact]
    public void TheFileKeepsNotesAndModes()
    {
        var word = new DictionaryWord("BAUS") { Mishearings = ["boss", "paws"], WhenItFits = new(["Boss"], StringComparer.OrdinalIgnoreCase), Note = "a team" };
        var entries = word.Entries();
        Assert.Equal("# note: a team\n# fits: boss -> BAUS", entries[0].FileLine);
        var read = DictionaryFile.Parse(DictionaryFile.Write(entries));
        Assert.Equal(entries.Select(e => e.FileLine), read.Select(e => e.FileLine));
        Assert.Equal(["boss", "paws"], DictionaryWord.Group(read).Single().Mishearings);
    }

    [Fact]
    public void SavingAWordFoldsInTheSameSpellingAndTakesTheNewMode()
    {
        List<DictionaryEntry> entries =
        [
            DictionaryEntry.Correction("cloth code", "Claude"),
            DictionaryEntry.Correction("rubo", "repo"),
            DictionaryEntry.Correction("cloud", "Claude"),
        ];
        var added = DictionaryWord.Saving(new DictionaryWord("repo") { Mishearings = ["ripo"] }, null, entries);
        Assert.Equal(["ripo", "rubo"], DictionaryWord.Group(added).Single(w => w.Write == "repo").Mishearings);
        var edited = DictionaryWord.Saving(new DictionaryWord("Claude") { Mishearings = ["clod"] }, "Claude", entries);
        Assert.Equal(["clod", "rubo"], edited.Select(e => e.Hear));
    }

    [Fact]
    public void MergingKeepsBothSidesAndLocalWins()
    {
        var local = DictionaryEntry.Correction("cloud code", "Claude Code") with { IsEnabled = false };
        var remote = DictionaryEntry.Correction("Cloud Code ", "Claude Code (remote)") with { Note = "ours" };
        var merged = DictionaryFile.Union([local], [remote, DictionaryEntry.Term("Vercel")]);
        Assert.Equal(["Claude Code", "Vercel"], merged.Select(e => e.Write));
        Assert.False(merged[0].IsEnabled);
        Assert.Equal("ours", merged[0].Note);
    }

    [Theory]
    [InlineData("my calendly", true)]
    [InlineData("My Calendly.", true)]
    [InlineData("  my  calendly!  ", true)]
    [InlineData("mycalendly", true)]
    [InlineData("send them my calendly please", false)]
    [InlineData("...", false)]
    public void SnippetsMatchTheWholeUtterance(string spoken, bool matches) =>
        Assert.Equal(matches, Snippet.Match(spoken, [new Snippet { Cue = "my calendly", Text = "c.com" }]) is not null);

    [Fact]
    public void SnippetFilesRoundTripAndMerge()
    {
        var read = SnippetFile.Decode(
            """[{"cue":"my calendly","text":"c.com"},{"cue":"intro","text":"Hey","enabled":false},{"cue":" ","text":"x"}]""");
        Assert.Equal([true, false], read.Select(s => s.IsEnabled));
        Assert.Equal(read.Select(s => s.Text), SnippetFile.Decode(SnippetFile.Encode(read)).Select(s => s.Text));
        var merged = SnippetFile.Merge([new Snippet { Cue = "Intro.", Text = "Hello" }], read);
        Assert.Equal("Hello", merged[1].Text);
        Assert.Equal(read[1].Id, merged[1].Id);
    }

    [Fact]
    public void SnippetFormattingWrapsAndUnwraps()
    {
        var bold = SnippetFormat.Apply(SnippetFormat.Style.Bold, "say hello now", 4, 9);
        Assert.Equal(("say **hello** now", 6, 11), (bold.Text, bold.Start, bold.End));
        Assert.Equal("say hello now", SnippetFormat.Apply(SnippetFormat.Style.Bold, bold.Text, 6, 11).Text);
        Assert.Equal("1. one\n2. two", SnippetFormat.Apply(SnippetFormat.Style.NumberedList, "- one\ntwo", 0, 9).Text);
        Assert.Equal("one\ntwo", SnippetFormat.Apply(SnippetFormat.Style.BulletList, "- one\n- two", 0, 11).Text);
        Assert.Equal("see [docs](url) here", SnippetFormat.Apply(SnippetFormat.Style.Link, "see docs here", 4, 8).Text);
    }

    [Theory]
    [InlineData("um, so, uh, when i pause, , you put commas , .", "So, when i pause, you put commas.")]
    [InlineData(", , , um, uh, erm, hello world , !", "Hello world!")]
    [InlineData("uh-huh, hmm, mhm, this is, , the the test , ?", "This is, the test?")]
    [InlineData("i'm sorry i missed your call", "I'm sorry i missed your call.")]
    [InlineData("I think so, um", "I think so.")]
    [InlineData("open google.com and v2.beta now. then stop", "Open google.com and v2.beta now. Then stop.")]
    public void Cleanup(string input, string expected) => Assert.Equal(expected, RuleBasedCleanup.Format(input));

    [Fact]
    public void CleanupCanKeepFillers()
    {
        Assert.Equal("Um, hello, world.", RuleBasedCleanup.Format("um, hello, , world", removeFillerWords: false));
        Assert.Equal("The the test.", RuleBasedCleanup.Format("the the test", removeFillerWords: false));
    }

    [Fact]
    public void WordsAreReplacedKeepingPunctuation()
    {
        var words = new TranscriptWords("Please ask cloth code, to check the rubo.");
        Assert.Equal(["Please", "ask", "cloth", "code", "to", "check", "the", "rubo"], words.Words);
        Assert.Equal("cloth code", words.Phrase(2, 3));
        Assert.Equal("Please ask Claude Code, to check the rubo.", words.Replacing(2, 3, "Claude Code"));
        Assert.Equal((2, 4), TranscriptWords.Selection((2, 2), 4));
        Assert.Null(TranscriptWords.Selection((3, 3), 3));
    }

    [Fact]
    public void OnlyChangedWordsAreMarked()
    {
        var words = WordDiff.Marking("He goes home\nnow.", "He go home\nnow.");
        Assert.Equal(["goes "], words.Where(w => w.IsNew).Select(w => w.Text));
        Assert.Equal("He goes home\nnow.", string.Concat(words.Select(w => w.Text)));
    }
}
