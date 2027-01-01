using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Grammar;
using Shush.Core.Support;
using Windows.ApplicationModel.DataTransfer;

namespace Shush.App.Dialogs;

/// <summary>Harper's spelling and grammar flags for one transcript. Mirrors <c>GrammarSheet.swift</c>.</summary>
internal static class GrammarDialog
{
    public static async Task ShowAsync(XamlRoot root, string original, Guid? runId)
    {
        var current = original;
        var text = Ui.Own(current, "DSLabelStyle");
        text.IsTextSelectionEnabled = true;
        var status = Ui.Hint("Checked on this PC by Harper. Nothing is sent anywhere.");
        var list = Ui.Column(8);
        var content = Ui.Column(12, status, text, list);
        content.MinWidth = 420;
        var dialog = Ui.Dialog(root, "Check grammar", content, runId is null ? "Copy" : "Save transcript", "Close");
        dialog.IsPrimaryButtonEnabled = false;

        async Task Check()
        {
            list.Children.Clear();
            if (HarperClient.Shared is not { } harper)
            {
                list.Children.Add(Ui.Hint("The grammar checker is not in this build."));
                return;
            }
            list.Children.Add(Ui.Hint("Checking…"));
            try
            {
                var source = current;
                var flags = await harper.CheckAsync(source, DictionaryStore.Shared.BiasPhrases);
                list.Children.Clear();
                if (flags.Count == 0) list.Children.Add(Ui.Hint("No problems found."));
                foreach (var flag in flags)
                {
                    var buttons = Ui.Line();
                    foreach (var fix in flag.Fixes.Take(3))
                    {
                        buttons.Children.Add(Ui.Button(fix.Text.Length == 0 ? "Remove" : fix.Text, () =>
                        {
                            // Positions belong to the text that was checked.
                            if (source != current) return;
                            current = GrammarFlag.Applying(fix, source);
                            text.Text = current;
                            dialog.IsPrimaryButtonEnabled = current != original;
                            _ = Check();
                        }));
                    }
                    list.Children.Add(Ui.Card(Ui.Column(4,
                        Ui.Own($"“{flag.Text}”"), Ui.Own(flag.Message, "DSHintStyle"), buttons)));
                }
            }
            catch (Exception ex)
            {
                Log.App.Error("Grammar check failed", ex);
                list.Children.Clear();
                list.Children.Add(Ui.Hint("The grammar check did not work."));
            }
        }

        _ = Check();
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            if (runId is { } id)
            {
                RunLog.Update(id, current);
            }
            else
            {
                var data = new DataPackage();
                data.SetText(current);
                Clipboard.SetContent(data);
            }
        }
        // Harper holds a lot of memory, so it only runs while the dialog is open.
        HarperClient.Shared?.Dispose();
    }
}
