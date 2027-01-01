using System.IO;
using System.Text.Json;
using Shush.Dictionary;

namespace Shush.Core.Support;

/// <summary>Snippets, in <c>snippets.json</c> next to the dictionary. Mirrors <c>SnippetStore.swift</c>.</summary>
public sealed class SnippetStore
{
    private static readonly Lazy<SnippetStore> LazyShared = new(() => new SnippetStore());
    public static SnippetStore Shared => LazyShared.Value;

    public IReadOnlyList<Snippet> Items { get; private set; } = [];
    public event Action? Changed;

    public static string FilePath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "snippets.json");

    private SnippetStore() => Load();

    private void Load()
    {
        try
        {
            Items = SnippetFile.Decode(File.ReadAllText(FilePath));
        }
        catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
        {
            Items = [];
        }
        catch (Exception ex) when (ex is JsonException or IOException)
        {
            // Keep a file Shush can't read, so a hand edit with a typo is not overwritten.
            Log.App.Error("Couldn't read snippets.json; keeping a copy", ex);
            try { File.Copy(FilePath, FilePath + ".unreadable", overwrite: true); } catch (IOException) { }
            Items = [];
        }
    }

    public Snippet? Match(string utterance) => Snippet.Match(utterance, Items);

    public void Replace(IEnumerable<Snippet> items)
    {
        Items = items.ToList();
        Save();
        Changed?.Invoke();
    }

    /// <summary>Takes the Drive copy, without counting as an edit made here.</summary>
    public void ApplyRemote(string json)
    {
        Items = SnippetFile.Decode(json);
        Save(push: false);
        Changed?.Invoke();
    }

    /// <summary>Raised after an edit made on this PC, so sync can push it.</summary>
    public event Action? Edited;

    private void Save(bool push = true)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath, SnippetFile.Encode(Items));
        if (push) Edited?.Invoke();
    }
}
