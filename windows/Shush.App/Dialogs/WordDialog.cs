using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.App.Dialogs;

/// <summary>Add or edit one dictionary word: its spelling, how it is misheard, and a note.</summary>
internal static class WordDialog
{
    public static async Task ShowAsync(XamlRoot root, DictionaryWord? word)
    {
        var always = word?.Mishearings.Where(m => !word.WhenItFits.Contains(m.ToLowerInvariant())).ToList() ?? [];
        var fits = word?.Mishearings.Where(m => word.WhenItFits.Contains(m.ToLowerInvariant())).ToList() ?? [];

        var write = Ui.Field(word?.Write ?? "", "Claude Code");
        var heard = Ui.Field(string.Join("\r", always), "cloud code", multiline: true);
        var sometimes = Ui.Field(string.Join("\r", fits), "cloud", multiline: true);
        var note = Ui.Field(word?.Note ?? "", "What it is, e.g. our AI coding tool");
        var warnings = Ui.Column(4);

        static List<string> Lines(TextBox box) => box.Text
            .Split(new[] { '\r', '\n', ',', '،' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .ToList();

        DictionaryWord Draft() => new(write.Text.Trim())
        {
            Mishearings = Lines(heard).Concat(Lines(sometimes)).ToList(),
            WhenItFits = new(Lines(sometimes).Select(m => m.ToLowerInvariant()), StringComparer.OrdinalIgnoreCase),
            Note = note.Text.Trim(),
            IsEnabled = word?.IsEnabled ?? true,
        };

        var content = Ui.Column(6,
            Ui.Text("Word or phrase", "DSHeaderStyle"), write,
            Ui.Text("Heard as: always replaced (one per line)", "DSHeaderStyle"), heard,
            Ui.Text("Heard as: replaced only when it fits", "DSHeaderStyle"), sometimes,
            Ui.Hint("“When it fits” needs the online model in Settings, which reads the sentence first."),
            Ui.Text("Note, optional", "DSHeaderStyle"), note,
            warnings);
        content.MinWidth = 400;

        var dialog = Ui.Dialog(root, word is null ? "New word" : "Edit word", content, "Save", "Cancel");
        void Check()
        {
            var draft = Draft();
            dialog.IsPrimaryButtonEnabled = draft.Write.Length > 0;
            warnings.Children.Clear();
            foreach (var warning in draft.Entries().SelectMany(DictionaryWarning.Check).Take(3))
            {
                warnings.Children.Add(Ui.Own(warning.Message, "DSDangerStyle"));
            }
        }
        foreach (var box in new[] { write, heard, sometimes }) box.TextChanged += (_, _) => Check();
        Check();

        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            DictionaryStore.Shared.Save(Draft(), word?.Write);
        }
    }
}
