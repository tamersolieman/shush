using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Support;
using Shush.Dictionary;

namespace Shush.App.Dialogs;

/// <summary>
/// "Fix a misheard word": select the words Shush got wrong in a transcript, type what was said,
/// and both the transcript and the dictionary are corrected. Mirrors <c>FixWordSheet.swift</c>.
/// </summary>
internal static class FixWordDialog
{
    /// <param name="runId">Null for another device's transcript, which can't be rewritten from here.</param>
    public static async Task ShowAsync(XamlRoot root, string transcript, Guid? runId)
    {
        var text = Ui.Field(transcript, "", multiline: true);
        text.IsReadOnly = true;
        text.MaxHeight = 160;
        var write = Ui.Field("", "What you said");
        var heard = Ui.Field("", "Select the words above");
        var note = Ui.Field("", "What it is, e.g. our AI coding tool");
        var fits = new CheckBox { Content = L.T("Replace only when it fits the sentence") };
        var selectedAt = -1;
        var selected = "";

        text.SelectionChanged += (_, _) =>
        {
            var picked = text.SelectedText.Trim();
            if (picked.Length == 0) return;
            selected = picked;
            selectedAt = text.SelectionStart + text.SelectedText.IndexOf(picked, StringComparison.Ordinal);
            heard.Text = picked;
        };

        var content = Ui.Column(6,
            Ui.Hint("Select the word Shush got wrong."), text,
            Ui.Text("Should be", "DSHeaderStyle"), write,
            Ui.Text("Heard as", "DSHeaderStyle"), heard,
            fits,
            Ui.Text("Note, optional", "DSHeaderStyle"), note);
        content.MinWidth = 400;

        var dialog = Ui.Dialog(root, "Fix a misheard word", content,
            runId is null ? "Save word" : "Save and fix transcript", "Cancel");
        void Check() => dialog.IsPrimaryButtonEnabled =
            write.Text.Trim().Length > 0 && heard.Text.Trim().Length > 0 && write.Text.Trim() != heard.Text.Trim();
        write.TextChanged += (_, _) => Check();
        heard.TextChanged += (_, _) => Check();
        Check();

        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;

        var mishearing = heard.Text.Trim();
        var word = new DictionaryWord(write.Text.Trim()) { Mishearings = [mishearing], Note = note.Text.Trim() };
        if (fits.IsChecked == true) word.WhenItFits.Add(mishearing.ToLowerInvariant());
        DictionaryStore.Shared.Save(word, null);

        if (runId is not { } id) return;
        // The text box counts a line break as one character; only the selected words change.
        var shown = text.Text;
        if (selectedAt < 0 || selectedAt + selected.Length > shown.Length
            || shown.Substring(selectedAt, selected.Length) != selected)
        {
            selected = mishearing;
            selectedAt = shown.IndexOf(selected, StringComparison.OrdinalIgnoreCase);
        }
        if (selectedAt < 0) return;
        var fixedText = shown[..selectedAt] + word.Write + shown[(selectedAt + selected.Length)..];
        RunLog.Update(id, fixedText.Replace('\r', '\n'));
    }
}
