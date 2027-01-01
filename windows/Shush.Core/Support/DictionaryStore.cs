using System.IO;
using Shush.Dictionary;

namespace Shush.Core.Support;

/// <summary>
/// The dictionary, persisted as a plain text file you can edit by hand. Mirrors
/// <c>DictionaryStore.swift</c> exactly, including the file format:
///
/// <code>
/// Anthropic
/// Vercel
/// cloud code -&gt; Claude Code
/// # off: whisper flow -&gt; Wispr Flow
/// </code>
///
/// A bare line is a term. <c>X -&gt; Y</c> is a correction. <c>#</c> starts a comment, and a
/// disabled entry is written as a <c>#off:</c> comment so it survives a round trip without
/// silently disappearing. The file is watched, so hand-editing it updates the app live.
/// </summary>
public sealed class DictionaryStore
{
    private static readonly Lazy<DictionaryStore> LazyShared = new(() => new DictionaryStore());
    public static DictionaryStore Shared => LazyShared.Value;

    public IReadOnlyList<DictionaryEntry> Entries { get; private set; } = [];
    public event Action? Changed;

    private FileSystemWatcher? _watcher;
    private volatile bool _isSaving;

    public static string FilePath
    {
        get
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush");
            Directory.CreateDirectory(dir);
            return Path.Combine(dir, "dictionary.txt");
        }
    }

    private DictionaryStore()
    {
        Load();
        StartWatching();
    }

    // MARK: - Editing

    public void Add(DictionaryEntry entry)
    {
        Entries = [.. Entries, entry];
        Save();
    }

    public void Update(DictionaryEntry entry)
    {
        Entries = Entries.Select(e => e.Id == entry.Id ? entry : e).ToList();
        Save();
    }

    public void Delete(Guid id)
    {
        Entries = Entries.Where(e => e.Id != id).ToList();
        Save();
    }

    /// <summary>Case- and diacritic-insensitive search across both sides of an entry.</summary>
    public IReadOnlyList<DictionaryEntry> Filtered(string query)
    {
        var trimmed = query.Trim();
        if (trimmed.Length == 0) return Entries;
        return Entries.Where(e =>
                e.Write.Contains(trimmed, StringComparison.InvariantCultureIgnoreCase) ||
                e.Hear.Contains(trimmed, StringComparison.InvariantCultureIgnoreCase))
            .ToList();
    }

    /// <summary>
    /// A corrector over the current entries. Rebuilt on demand — compiling a few dozen small
    /// regexes is cheap next to transcription, and caching it invites staleness.
    /// </summary>
    public DictionaryCorrector Corrector => new(Entries);

    public IReadOnlyList<string> BiasPhrases => DictionaryBiasing.BiasPhrases(Entries);

    // MARK: - Persistence

    private void Load()
    {
        try
        {
            var text = File.ReadAllText(FilePath);
            Entries = Parse(text);
        }
        catch
        {
            Entries = [];
        }
        Changed?.Invoke();
    }

    public static List<DictionaryEntry> Parse(string text)
    {
        var result = new List<DictionaryEntry>();
        foreach (var rawLine in text.Split('\n'))
        {
            var line = rawLine.Trim();
            if (line.Length == 0) continue;

            // "# off:" is a disabled entry; any other comment is just a comment.
            var isEnabled = true;
            if (line.StartsWith('#'))
            {
                var stripped = line[1..].Trim();
                if (!stripped.StartsWith("off:", StringComparison.OrdinalIgnoreCase)) continue;
                line = stripped[4..].Trim();
                isEnabled = false;
                if (line.Length == 0) continue;
            }

            var arrowIndex = line.IndexOf("->", StringComparison.Ordinal);
            if (arrowIndex >= 0)
            {
                var hear = line[..arrowIndex].Trim();
                var write = line[(arrowIndex + 2)..].Trim();
                if (hear.Length == 0 || write.Length == 0) continue;
                result.Add(new DictionaryEntry { EntryKind = DictionaryEntry.Kind.Correction, Write = write, Hear = hear, IsEnabled = isEnabled });
                continue;
            }

            result.Add(new DictionaryEntry { EntryKind = DictionaryEntry.Kind.Term, Write = line, IsEnabled = isEnabled });
        }
        return result;
    }

    private const string Header =
        "# Shush dictionary\n" +
        "#\n" +
        "#   Anthropic                 a term — the engine is told this word exists\n" +
        "#   cloud code -> Claude Code a correction — when you hear X, write Y\n" +
        "#   # off: some rule -> Rule  a disabled entry\n" +
        "#\n" +
        "# Edit this file directly if you like; the app picks up changes immediately.\n\n";

    private void Save()
    {
        _isSaving = true;
        try
        {
            var body = string.Join("\n", Entries.Select(e => e.FileLine));
            File.WriteAllText(FilePath, Header + body + "\n");
        }
        finally
        {
            _isSaving = false;
        }
        Changed?.Invoke();
    }

    // MARK: - External edits

    /// <summary>Watches the file so a hand edit shows up in the app without a relaunch.</summary>
    private void StartWatching()
    {
        _watcher?.Dispose();
        _watcher = new FileSystemWatcher(Path.GetDirectoryName(FilePath)!, Path.GetFileName(FilePath))
        {
            NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.Size,
        };
        _watcher.Changed += (_, _) => { if (!_isSaving) Load(); };
        _watcher.EnableRaisingEvents = true;
    }
}
