using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Dictionary;

namespace Shush.App.Pages;

/// <summary>
/// Add-or-edit dialog for one dictionary entry — the WinUI equivalent of
/// DictionaryPanel.swift's <c>DictionaryEditor</c> sheet. Construct with <c>entry: null</c> to
/// add, or an existing entry to edit; <see cref="Result"/> holds the entry to save once the
/// user confirms.
/// </summary>
public sealed partial class DictionaryEntryDialog : ContentDialog
{
    private readonly DictionaryEntry? _editing;
    private bool _isLoading;

    /// <summary>Set by <see cref="ContentDialog_PrimaryButtonClick"/> just before the dialog closes.</summary>
    public DictionaryEntry? Result { get; private set; }

    public DictionaryEntryDialog(DictionaryEntry? entry)
    {
        InitializeComponent();
        _editing = entry;
        Title = entry is null ? "New entry" : "Edit entry";

        _isLoading = true;
        try
        {
            var kind = entry?.EntryKind ?? DictionaryEntry.Kind.Term;
            KindRadioButtons.SelectedItem = kind == DictionaryEntry.Kind.Correction
                ? CorrectionRadioButton
                : TermRadioButton;
            HearTextBox.Text = entry?.Hear ?? "";
            WriteTextBox.Text = entry?.Write ?? "";
        }
        finally
        {
            _isLoading = false;
        }

        UpdateFieldVisibility();
        Revalidate();
    }

    private DictionaryEntry.Kind SelectedKind =>
        ReferenceEquals(KindRadioButtons.SelectedItem, CorrectionRadioButton)
            ? DictionaryEntry.Kind.Correction
            : DictionaryEntry.Kind.Term;

    private DictionaryEntry Draft => new()
    {
        Id = _editing?.Id ?? Guid.NewGuid(),
        EntryKind = SelectedKind,
        Write = WriteTextBox.Text.Trim(),
        Hear = SelectedKind == DictionaryEntry.Kind.Correction ? HearTextBox.Text.Trim() : "",
        IsEnabled = _editing?.IsEnabled ?? true,
    };

    private void KindRadioButtons_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading) return;
        UpdateFieldVisibility();
        Revalidate();
    }

    private void Field_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_isLoading) return;
        Revalidate();
    }

    private void UpdateFieldVisibility()
    {
        var isCorrection = SelectedKind == DictionaryEntry.Kind.Correction;
        HearFieldPanel.Visibility = isCorrection ? Visibility.Visible : Visibility.Collapsed;
        WriteFieldLabel.Text = isCorrection ? "WRITE" : "WORD OR PHRASE";
        WriteTextBox.PlaceholderText = isCorrection ? "Claude Code" : "Anthropic";
    }

    /// <summary>Recomputes validity and the live false-positive warnings for the current draft.</summary>
    private void Revalidate()
    {
        var draft = Draft;
        var isValid = draft.Write.Length > 0 && (draft.EntryKind == DictionaryEntry.Kind.Term || draft.Hear.Length > 0);
        IsPrimaryButtonEnabled = isValid;

        var warnings = DictionaryWarning.Check(draft).Select(w => w.Message).ToList();
        WarningsItemsControl.ItemsSource = warnings;
    }

    private void ContentDialog_PrimaryButtonClick(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        var draft = Draft;
        if (draft.Write.Length == 0 || (draft.EntryKind == DictionaryEntry.Kind.Correction && draft.Hear.Length == 0))
        {
            args.Cancel = true;
            return;
        }

        Result = draft;
    }
}
