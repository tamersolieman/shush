using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Shush.Core.Core;
using Shush.Core.Support;
using Shush.Dictionary;
using Windows.ApplicationModel.DataTransfer;

namespace Shush.App;

/// <summary>
/// The preview for selected text: pick a tone, read the result, then Replace, Copy or close.
/// Mirrors <c>RewritePanel.swift</c>.
/// </summary>
internal static class RewriteWindow
{
    private static Overlay? _current;
    private static CancellationTokenSource? _running;

    private static readonly (Tone Tone, string Title)[] Tones =
    [
        (Tone.Fix, "Fix"), (Tone.Rephrase, "Rephrase"), (Tone.Enhance, "Enhance"),
        (Tone.Friendly, "Friendly"), (Tone.Formal, "Formal"),
    ];

    public static void Close()
    {
        _running?.Cancel();
        _current?.Close();
        _current = null;
    }

    public static async Task OpenAsync()
    {
        Close();
        var target = Selection.Foreground;
        var text = await Selection.CopyAsync();
        if (string.IsNullOrWhiteSpace(text)) return;
        Show(text, target);
    }

    private static void Show(string original, nint target)
    {
        var result = Ui.Own("", "DSLabelStyle");
        result.IsTextSelectionEnabled = true;
        var problem = Ui.Own("", "DSDangerStyle");
        string? rewritten = null;

        var copy = Ui.Link("Copy", () =>
        {
            if (rewritten is null) return;
            var data = new DataPackage();
            data.SetText(rewritten);
            Clipboard.SetContent(data);
            Close();
        });
        var replace = Ui.Primary("Replace", () => { });
        replace.Click += async (_, _) =>
        {
            if (rewritten is null) return;
            if (await Selection.ReplaceAsync(target, original, rewritten)) Close();
            else problem.Text = L.T("Could not replace it. Copy and paste instead.");
        };

        var tabs = Ui.Line();
        tabs.Spacing = 4;

        async Task Run(Tone tone)
        {
            _running?.Cancel();
            var cancel = _running = new CancellationTokenSource();
            for (var i = 0; i < Tones.Length; i++)
            {
                ((Button)tabs.Children[i]).Style = (Style)Application.Current.Resources[
                    Tones[i].Tone == tone ? "DSPrimaryButtonStyle" : "DSSecondaryButtonStyle"];
                ((Button)tabs.Children[i]).Padding = new Thickness(8, 0, 8, 0);
                ((Button)tabs.Children[i]).MinWidth = 0;
            }
            rewritten = null;
            copy.IsEnabled = replace.IsEnabled = false;
            problem.Text = "";
            result.Text = L.T("Rewriting…");
            try
            {
                var text = await OnlineModel.RewriteAsync(
                    original, tone, DictionaryStore.Shared.BiasPhrases, cancel.Token);
                if (cancel.IsCancellationRequested) return;
                rewritten = result.Text = text;
                copy.IsEnabled = replace.IsEnabled = true;
            }
            catch (Exception ex)
            {
                if (cancel.IsCancellationRequested) return;
                result.Text = "";
                problem.Text = L.T(ex.Message);
            }
        }

        foreach (var (tone, title) in Tones) tabs.Children.Add(Ui.Button(title, () => _ = Run(tone)));

        var header = new Grid { ColumnSpacing = 8 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var close = Ui.Link("✕", Close);
        Grid.SetColumn(close, 1);
        header.Children.Add(tabs);
        header.Children.Add(close);

        var body = new Grid { RowSpacing = 8 };
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var scroll = new ScrollViewer { Content = result };
        var footer = Ui.Column(4, problem, Ui.Line(copy, replace));
        Grid.SetRow(scroll, 1);
        Grid.SetRow(footer, 2);
        body.Children.Add(header);
        body.Children.Add(scroll);
        body.Children.Add(footer);

        var card = Ui.Card(body);
        card.CornerRadius = new CornerRadius(0);
        card.Padding = new Thickness(12);
        var escape = new KeyboardAccelerator { Key = Windows.System.VirtualKey.Escape };
        escape.Invoked += (_, _) => Close();
        card.KeyboardAccelerators.Add(escape);

        _current = new Overlay(card);
        _current.Show(460, 300, atPointer: true);
        _ = Run(Tone.Fix);
    }
}
