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

    /// <summary>Adds or edits a word with all its mishearings. <paramref name="original"/> is the spelling being edited.</summary>
    public void Save(DictionaryWord word, string? original)
    {
        Entries = DictionaryWord.Saving(word, original, Entries);
        Save();
    }

    public void SetEnabled(string write, bool enabled)
    {
        Entries = Entries.Select(e => e.Write == write ? e with { IsEnabled = enabled } : e).ToList();
        Save();
    }

    public void Delete(string write)
    {
        Entries = Entries.Where(e => e.Write != write).ToList();
        Save();
    }

    /// <summary>Case- and diacritic-insensitive search across both sides of an entry and its note.</summary>
    public IReadOnlyList<DictionaryEntry> Filtered(string query)
    {
        var trimmed = query.Trim();
        if (trimmed.Length == 0) return Entries;
        return Entries.Where(e =>
                e.Write.Contains(trimmed, StringComparison.InvariantCultureIgnoreCase) ||
                e.Hear.Contains(trimmed, StringComparison.InvariantCultureIgnoreCase) ||
                e.Note.Contains(trimmed, StringComparison.InvariantCultureIgnoreCase))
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
            // Entries keep their identity across a reload, so an open editor still finds them.
            var known = Entries.GroupBy(e => e.FileLine).ToDictionary(g => g.Key, g => g.First().Id);
            Entries = Parse(text).Select(e => known.TryGetValue(e.FileLine, out var id) ? e with { Id = id } : e).ToList();
        }
        catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
        {
            Entries = [];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // Held by an editor for a moment: keep what is loaded, or the next save would
            // write an empty dictionary over it.
            Log.App.Error("Couldn't read dictionary.txt", ex);
            return;
        }
        Changed?.Invoke();
    }

    public static List<DictionaryEntry> Parse(string text) => DictionaryFile.Parse(text);

    /// <summary>Raised after an edit made on this PC, so sync can push it.</summary>
    public event Action? Edited;

    /// <summary>Takes the Drive copy, without counting as an edit made here.</summary>
    public void ApplyRemote(string text)
    {
        Write(text);
        Load();
    }

    /// <summary>Folds the Drive copy into this one when both changed since they last agreed.</summary>
    public void Merge(string remoteText)
    {
        Entries = DictionaryFile.Union(Entries, Parse(remoteText));
        Save();
    }

    private void Write(string text)
    {
        _isSaving = true;
        try
        {
            File.WriteAllText(FilePath, text);
        }
        finally
        {
            _isSaving = false;
        }
    }

    private void Save()
    {
        Write(DictionaryFile.Write(Entries));
        Changed?.Invoke();
        Edited?.Invoke();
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
