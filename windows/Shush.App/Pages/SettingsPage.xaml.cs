using System.Diagnostics;
using System.Reflection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Core;
using Shush.Core.Support;

namespace Shush.App.Pages;

/// <summary>
/// Port of SettingsWindow.swift's <c>SettingsPageView</c>. Every control here is wired
/// directly to <c>Settings.Shared</c> in code-behind — read on <see cref="Page_Loaded"/>,
/// written and <see cref="Settings.Save"/>d on each change — matching the simple
/// code-behind style the rest of Shush.App uses (see MainWindow.xaml.cs) rather than
/// introducing a binding/MVVM layer for one page.
///
/// <see cref="_isLoading"/> guards the population pass in <see cref="Page_Loaded"/> so
/// setting a ComboBox's initial selection or a ToggleSwitch's initial state doesn't
/// immediately write that same value straight back to <see cref="Settings"/>.
/// </summary>
public sealed partial class SettingsPage : Page
{
    private bool _isLoading;
    private readonly KeyRecorder _keyRecorder = new();

    public SettingsPage()
    {
        InitializeComponent();
    }

    private void Page_Unloaded(object sender, RoutedEventArgs e)
    {
        // Navigating away mid-capture must not leave the low-level keyboard hook installed -
        // every keystroke anywhere in the OS would otherwise keep getting swallowed forever.
        _keyRecorder.Stop();
    }

    private void Page_Loaded(object sender, RoutedEventArgs e)
    {
        _isLoading = true;
        try
        {
            var settings = Settings.Shared;

            SelectByTag(ThemeComboBox, settings.Appearance.ToString());
            SelectByTag(EngineComboBox, settings.Engine.ToString());
            SelectByTag(AutoDeleteComboBox, settings.AutoDeleteInterval.ToString());

            PushToTalkKeyButtonText.Text = settings.PushToTalkKey.DisplayName;
            PushToTalkEnabledToggle.IsOn = settings.PushToTalkEnabled;
            CompareModeToggle.IsOn = settings.CompareMode;

            LanguageComboBox.Text = settings.SpeechLanguage;
            TranslateToEnglishToggle.IsOn = settings.TranslateToEnglish;
            TranslateToEnglishToggle.IsEnabled = settings.SpeechLanguage != "auto";

            VadEnabledToggle.IsOn = settings.VadEnabled;
            RemoveFillerWordsToggle.IsOn = settings.RemoveFillerWords;
            LearnFromCorrectionsToggle.IsOn = settings.LearnFromCorrectionsEnabled;

            MicrophoneComboBox.Text = settings.MicrophoneDeviceId ?? "Default";
            MuteWhileRecordingToggle.IsOn = settings.MuteWhileRecording;
            SoundEnabledToggle.IsOn = settings.SoundEnabled;

            CleanupEnabledToggle.IsOn = settings.CleanupEnabled;

            HistoryLimitNumberBox.Value = settings.HistoryLimit;

            ShowWhatsNewToggle.IsOn = settings.ShowWhatsNew;
            VersionValueText.Text = "v" + AppVersion();
            AppDataDirectoryValueText.Text = RunLog.Directory;
        }
        finally
        {
            _isLoading = false;
        }
    }

    // ================= Appearance =================

    private void ThemeComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading) return;
        if (TryGetSelectedTag(ThemeComboBox, out var tag) && Enum.TryParse<AppearanceMode>(tag, out var mode))
        {
            Settings.Shared.Appearance = mode;
            Settings.Shared.Save();
        }
    }

    // ================= Dictation =================

    private void PushToTalkKeyButton_Click(object sender, RoutedEventArgs e)
    {
        if (_keyRecorder.IsRecording)
        {
            // Clicking again while recording cancels it, rather than starting a second
            // concurrent hook - Start() would stop the first anyway, but this reads clearer.
            _keyRecorder.Stop();
            PushToTalkKeyButtonText.Text = Settings.Shared.PushToTalkKey.DisplayName;
            return;
        }

        PushToTalkKeyButtonText.Text = "Press any key…";
        var started = _keyRecorder.Start(OnKeyCaptured);
        if (!started) PushToTalkKeyButtonText.Text = Settings.Shared.PushToTalkKey.DisplayName;
    }

    private void OnKeyCaptured(PushToTalkKey key)
    {
        // The low-level hook callback runs on whatever thread installed it - here, the UI
        // thread that owns this page's DispatcherQueue, but marshal anyway rather than assume,
        // matching every other cross-thread event this codebase subscribes to.
        DispatcherQueue.TryEnqueue(() =>
        {
            Settings.Shared.PushToTalkKey = key;
            Settings.Shared.Save();
            PushToTalkKeyButtonText.Text = key.DisplayName;

            // Takes effect immediately, same as toggling PushToTalkEnabled - no restart needed.
            App.Dictation.ReloadHotkey();
        });
    }

    private void PushToTalkEnabledToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.PushToTalkEnabled = PushToTalkEnabledToggle.IsOn;
        Settings.Shared.Save();

        // Hold-to-talk vs. press-to-toggle is read by DictationController.Activate()'s
        // OnPress/OnRelease closures at hotkey-registration time, not on every press — so
        // without this the toggle wouldn't take effect until the next app restart.
        App.Dictation.ReloadHotkey();
    }

    // ================= Model =================

    private void EngineComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading) return;
        if (TryGetSelectedTag(EngineComboBox, out var tag) && Enum.TryParse<SpeechEngineChoice>(tag, out var choice))
        {
            Settings.Shared.Engine = choice;
            Settings.Shared.Save();
        }
    }

    private void CompareModeToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.CompareMode = CompareModeToggle.IsOn;
        Settings.Shared.Save();
    }

    // ================= Speech Recognition =================

    private void LanguageComboBox_LostFocus(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        var text = LanguageComboBox.Text?.Trim();
        var value = string.IsNullOrEmpty(text) ? "auto" : text;
        if (value == Settings.Shared.SpeechLanguage) return;

        Settings.Shared.SpeechLanguage = value;
        Settings.Shared.Save();
        LanguageComboBox.Text = value;
        TranslateToEnglishToggle.IsEnabled = value != "auto";
    }

    private void TranslateToEnglishToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.TranslateToEnglish = TranslateToEnglishToggle.IsOn;
        Settings.Shared.Save();
    }

    // ================= Transcription =================

    private void VadEnabledToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.VadEnabled = VadEnabledToggle.IsOn;
        Settings.Shared.Save();
    }

    private void RemoveFillerWordsToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.RemoveFillerWords = RemoveFillerWordsToggle.IsOn;
        Settings.Shared.Save();
    }

    private void LearnFromCorrectionsToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.LearnFromCorrectionsEnabled = LearnFromCorrectionsToggle.IsOn;
        Settings.Shared.Save();
    }

    // ================= Audio =================

    private void MicrophoneComboBox_LostFocus(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        var text = MicrophoneComboBox.Text?.Trim();
        var value = string.IsNullOrEmpty(text) || text == "Default" ? null : text;
        if (value == Settings.Shared.MicrophoneDeviceId) return;

        Settings.Shared.MicrophoneDeviceId = value;
        Settings.Shared.Save();
        MicrophoneComboBox.Text = value ?? "Default";
    }

    private void MuteWhileRecordingToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.MuteWhileRecording = MuteWhileRecordingToggle.IsOn;
        Settings.Shared.Save();
    }

    private void SoundEnabledToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.SoundEnabled = SoundEnabledToggle.IsOn;
        Settings.Shared.Save();
    }

    // ================= Cleanup =================

    private void CleanupEnabledToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.CleanupEnabled = CleanupEnabledToggle.IsOn;
        Settings.Shared.Save();
    }

    // ================= History =================

    private void HistoryLimitNumberBox_ValueChanged(NumberBox sender, NumberBoxValueChangedEventArgs args)
    {
        if (_isLoading) return;
        if (double.IsNaN(args.NewValue)) return;

        Settings.Shared.HistoryLimit = (int)args.NewValue;
        Settings.Shared.Save();
    }

    private void AutoDeleteComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isLoading) return;
        if (TryGetSelectedTag(AutoDeleteComboBox, out var tag) && Enum.TryParse<AutoDeleteInterval>(tag, out var interval))
        {
            Settings.Shared.AutoDeleteInterval = interval;
            Settings.Shared.Save();
        }
    }

    // ================= About =================

    private void ShowWhatsNewToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading) return;
        Settings.Shared.ShowWhatsNew = ShowWhatsNewToggle.IsOn;
        Settings.Shared.Save();
    }

    private void VisitWebsiteButton_Click(object sender, RoutedEventArgs e)
    {
        Process.Start(new ProcessStartInfo("https://www.tamersolieman.com") { UseShellExecute = true });
    }

    private void OpenAppDataDirectoryButton_Click(object sender, RoutedEventArgs e)
    {
        Process.Start(new ProcessStartInfo(RunLog.Directory) { UseShellExecute = true });
    }

    private static string AppVersion()
    {
        var version = Assembly.GetExecutingAssembly().GetName().Version;
        return version is null ? "—" : version.ToString();
    }

    // ================= Helpers =================

    private static void SelectByTag(ComboBox comboBox, string tag)
    {
        foreach (var item in comboBox.Items)
        {
            if (item is ComboBoxItem { Tag: string itemTag } comboBoxItem && itemTag == tag)
            {
                comboBox.SelectedItem = comboBoxItem;
                return;
            }
        }
    }

    private static bool TryGetSelectedTag(ComboBox comboBox, out string tag)
    {
        if (comboBox.SelectedItem is ComboBoxItem { Tag: string itemTag })
        {
            tag = itemTag;
            return true;
        }

        tag = "";
        return false;
    }
}
