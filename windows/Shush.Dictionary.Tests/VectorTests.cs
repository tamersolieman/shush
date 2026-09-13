using System.Text.Json;
using System.Text.Json.Serialization;
using Xunit;

namespace Shush.Dictionary.Tests;

/// <summary>
/// Runs the shared behavioural contract in <c>shared/dictionary-test-vectors.json</c>.
///
/// The macOS app reimplements this logic in Swift and runs the identical file. That's the
/// only thing keeping two independent implementations honest — there's no shared binary.
/// </summary>
public class VectorTests
{
    private sealed record Vectors(int Version, List<VectorCase> Cases);

    private sealed record VectorCase(
        string Name,
        List<VectorEntry> Entries,
        string Input,
        string Expected,
        [property: JsonPropertyName("expectedCorrections")] List<ExpectedCorrection> ExpectedCorrections);

    private sealed record VectorEntry(string Kind, string? Hear, string Write, bool? IsEnabled)
    {
        public DictionaryEntry AsEntry() => new()
        {
            EntryKind = Kind == "correction" ? DictionaryEntry.Kind.Correction : DictionaryEntry.Kind.Term,
            Write = Write,
            Hear = Hear ?? "",
            IsEnabled = IsEnabled ?? true,
        };
    }

    private sealed record ExpectedCorrection(string To, int Count);

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNameCaseInsensitive = true,
    };

    /// <summary>
    /// Finds <c>shared/dictionary-test-vectors.json</c> by walking up from the test
    /// assembly's location — the file lives at the repo root, shared with the macOS side, not
    /// copied into this project.
    /// </summary>
    private static string FindVectorsFile()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, "shared", "dictionary-test-vectors.json");
            if (File.Exists(candidate)) return candidate;
            dir = dir.Parent;
        }

        throw new FileNotFoundException("shared/dictionary-test-vectors.json not found above " + AppContext.BaseDirectory);
    }

    private static Vectors Load()
    {
        var json = File.ReadAllText(FindVectorsFile());
        return JsonSerializer.Deserialize<Vectors>(json, JsonOptions)
               ?? throw new InvalidOperationException("failed to parse vectors file");
    }

    [Fact(DisplayName = "every shared vector produces the contracted output")]
    public void Vectors_ProduceContractedOutput()
    {
        var vectors = Load();
        Assert.NotEmpty(vectors.Cases);

        foreach (var testCase in vectors.Cases)
        {
            var corrector = new DictionaryCorrector(testCase.Entries.Select(e => e.AsEntry()));
            var (text, applied) = corrector.Apply(testCase.Input);

            Assert.Equal(testCase.Expected, text);
            Assert.Equal(
                testCase.ExpectedCorrections.Count,
                applied.Count);

            // Order-insensitive: which rule fires first is an implementation detail of the
            // longest-first sort, but *what* fired and how often is contractual.
            foreach (var expected in testCase.ExpectedCorrections)
            {
                var match = applied.FirstOrDefault(a => a.To == expected.To);
                Assert.NotNull(match);
                Assert.Equal(expected.Count, match!.Count);
            }
        }
    }

    [Fact(DisplayName = "bias list is capped and de-duplicated")]
    public void BiasList_CappedAndDeduplicated()
    {
        var entries = Enumerable.Range(0, 100).Select(i => DictionaryEntry.Term($"Word{i}"))
            .Append(DictionaryEntry.Term("Word0"));
        var phrases = DictionaryBiasing.BiasPhrases(entries);

        Assert.Equal(DictionaryBiasing.BiasLimit, phrases.Count);
        Assert.Equal(phrases.Count, phrases.Distinct().Count());
    }

    [Fact(DisplayName = "disabled entries are excluded from biasing")]
    public void BiasSkipsDisabled()
    {
        DictionaryEntry[] entries =
        [
            new() { EntryKind = DictionaryEntry.Kind.Term, Write = "Kept" },
            new() { EntryKind = DictionaryEntry.Kind.Term, Write = "Skipped", IsEnabled = false },
        ];
        Assert.Equal(["Kept"], DictionaryBiasing.BiasPhrases(entries));
    }

    [Fact(DisplayName = "an ordinary word used as a trigger is flagged")]
    public void WarnsOnCommonWord()
    {
        var entry = DictionaryEntry.Correction("cloud", "Claude");
        Assert.NotEmpty(DictionaryWarning.Check(entry));
    }

    [Fact(DisplayName = "a distinctive phrase is not flagged")]
    public void DoesNotWarnOnDistinctivePhrase()
    {
        var entry = DictionaryEntry.Correction("clawed code", "Claude Code");
        Assert.Empty(DictionaryWarning.Check(entry));
    }
}
