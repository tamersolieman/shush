using System.Diagnostics;
using System.Reflection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.Core.Core;
using Shush.Core.Support;
using Shush.Core.Sync;
using Shush.Core.Transcription;

namespace Shush.App.Pages;

/// <summary>
/// Port of SettingsWindow.swift. Every control writes straight to <c>Settings.Shared</c>.
/// </summary>
public sealed partial class SettingsPage : Page
{
    private readonly KeyRecorder _keyRecorder = new();
    private readonly TextBlock _syncStatus = Ui.Own("", "DSHintStyle");
    private CancellationTokenSource? _signingIn;

    public SettingsPage()
    {
        InitializeComponent();
        Build();
        Loaded += (_, _) => SyncEngine.Shared.Changed += Sync_Changed;
        Unloaded += (_, _) =>
        {
            // Leaving mid-capture must not leave the keyboard hook swallowing every key.
            _keyRecorder.Stop();
            _signingIn?.Cancel();
            SyncEngine.Shared.Changed -= Sync_Changed;
        };
    }

    private static Settings S => Settings.Shared;

    private static void Save(Action change)
    {
        change();
        S.Save();
    }

    private static ToggleSwitch Switch(bool on, Action<bool> set) => Ui.Toggle(on, value => Save(() => set(value)));

    private static ComboBox Choice<T>(IEnumerable<(T Value, string Title)> options, T selected, Action<T> set)
    {
        var box = new ComboBox { MinWidth = 180 };
        foreach (var (value, title) in options)
        {
            var item = new ComboBoxItem { Content = L.T(title), Tag = value };
            box.Items.Add(item);
            if (EqualityComparer<T>.Default.Equals(value, selected)) box.SelectedItem = item;
        }
        box.SelectionChanged += (_, _) =>
        {
            if (box.SelectedItem is ComboBoxItem { Tag: T value }) Save(() => set(value));
        };
        return box;
    }

    private static TextBox Line(string value, string placeholder, Action<string> set)
    {
        var box = Ui.Field(value, placeholder);
        box.MinWidth = 300;
        box.LostFocus += (_, _) => Save(() => set(box.Text.Trim()));
        return box;
    }

    private void Build()
    {
        var sections = Ui.Column(16, Ui.Text("Settings", "DSTitleStyle"),
            Account(), Appearance(), Dictation(), Speech(), Audio(), Writing(), Online(), History(), About());
        sections.MaxWidth = 760;
        sections.Margin = new Thickness(32);
        Host.Children.Clear();
        Host.Children.Add(new ScrollViewer { Content = sections });
    }

    // MARK: - Account

    private FrameworkElement Account()
    {
        var button = GoogleAuth.IsSignedIn
            ? Ui.Button("Sign out", () => _ = SignOutAsync())
            : Ui.Primary("Sign in with Google", () => _ = SignInAsync());

        var secret = new PasswordBox
        {
            MinWidth = 300,
            PlaceholderText = L.T(GoogleAuth.HasSecret ? "Saved" : "GOCSPX-…"),
        };
        secret.PasswordChanged += (_, _) =>
        {
            if (secret.Password.Trim().Length > 0) SecretStore.Write(GoogleAuth.SecretName, secret.Password.Trim());
        };

        var account = Ui.Own(GoogleAuth.IsSignedIn ? S.GoogleAccountEmail ?? L.T("Signed in") : "", "DSHintStyle");
        account.VerticalAlignment = VerticalAlignment.Center;
        ShowSyncStatus();

        var status = Ui.Column(4, _syncStatus);
        status.Margin = new Thickness(16, 8, 16, 8);

        var rows = new List<FrameworkElement>
        {
            Ui.Row("Google account", Ui.Line(account, button),
                "Keeps your dictionary, snippets, transcripts and stats in step with your Mac, in a Drive folder only Shush can see."),
        };
        if (!GoogleAuth.IsSignedIn)
        {
            rows.Add(Ui.Row("Google client secret", secret,
                "Needed once. It is the value in GoogleOAuthSecret.swift on your Mac. It stays on this PC, encrypted."));
        }
        else
        {
            rows.Add(Ui.Row("Sync", Ui.Line(
                Ui.Button("Sync now", () => _ = SyncEngine.Shared.SyncAsync()),
                Switch(S.SyncEnabled, on => S.SyncEnabled = on))));
            rows.Add(status);
        }
        return Ui.Section("ACCOUNT", rows.ToArray());
    }

    private void Sync_Changed() => DispatcherQueue.TryEnqueue(ShowSyncStatus);

    private void ShowSyncStatus() => _syncStatus.Text = SyncEngine.Shared.LastError
        ?? (SyncEngine.Shared.LastSync is { } at ? $"{L.T("Last synced")} {at:t}" : "");

    private async Task SignInAsync()
    {
        _signingIn?.Cancel();
        var cancel = _signingIn = new CancellationTokenSource();
        try
        {
            var email = await GoogleAuth.SignInAsync(cancel.Token);
            Save(() =>
            {
                S.GoogleAccountEmail = email;
                S.SyncEnabled = true;
            });
            Build();
            await SyncEngine.Shared.SyncAsync();
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception ex)
        {
            Log.App.Error("Google sign-in failed", ex);
            await Ui.Dialog(XamlRoot, "Google account", Ui.Text(ex.Message), null, "Close").ShowAsync();
        }
    }

    private async Task SignOutAsync()
    {
        await GoogleAuth.SignOutAsync();
        Save(() =>
        {
            S.GoogleAccountEmail = null;
            S.SyncEnabled = false;
        });
        Build();
    }

    // MARK: - Appearance

    private FrameworkElement Appearance() => Ui.Section("APPEARANCE",
        Ui.Row("Theme", Choice(
            new[] { (AppearanceMode.System, "System"), (AppearanceMode.Light, "Light"), (AppearanceMode.Dark, "Dark") },
            S.Appearance, value => S.Appearance = value)),
        Ui.Row("Application language", Choice(
            new[] { (false, "English"), (true, "العربية") },
            S.ArabicInterface, value =>
            {
                if (S.ArabicInterface == value) return;
                S.ArabicInterface = value;
                DispatcherQueue.TryEnqueue(() => (App.MainWindowInstance as MainWindow)?.Relocalize());
            })));

    // MARK: - Dictation

    private FrameworkElement Dictation()
    {
        var key = new Button
        {
            Content = S.PushToTalkKey.DisplayName,
            Style = (Style)Application.Current.Resources["DSSecondaryButtonStyle"],
        };
        key.Click += (_, _) =>
        {
            if (_keyRecorder.IsRecording)
            {
                _keyRecorder.Stop();
                key.Content = S.PushToTalkKey.DisplayName;
                return;
            }
            key.Content = L.T("Press any key…");
            var started = _keyRecorder.Start(captured => DispatcherQueue.TryEnqueue(() =>
            {
                Save(() => S.PushToTalkKey = captured);
                key.Content = captured.DisplayName;
                App.Dictation.ReloadHotkey();
            }));
            if (!started) key.Content = S.PushToTalkKey.DisplayName;
        };

        return Ui.Section("DICTATION",
            Ui.Row("Shortcut", key),
            Ui.Row("Hold to talk", Ui.Toggle(S.PushToTalkEnabled, on =>
            {
                Save(() => S.PushToTalkEnabled = on);
                App.Dictation.ReloadHotkey();
            }), "Off: press once to start and once to stop."),
            Ui.Row("Cancel", Ui.Text("Escape", "DSHintStyle")));
    }

    // MARK: - Speech

    private FrameworkElement Speech() => Ui.Section("SPEECH RECOGNITION",
        Ui.Row("Speech engine", Choice(
            new[] { (SpeechEngineChoice.Whisper, "Whisper"), (SpeechEngineChoice.WindowsSpeech, "Windows Speech") },
            S.Engine, value => S.Engine = value)),
        Ui.Row("Accuracy", Choice(
            new[] { (false, "Fast"), (true, "Accurate (470 MB download)") },
            S.AccurateModel, value =>
            {
                S.AccurateModel = value;
                if (value) _ = App.FetchAccurateModelAsync();
            }), "For English and other languages. Arabic has its own model."),
        Ui.Row("Language", Choice(
            new[]
            {
                ("auto", "Automatic"), ("en", "English"), ("fr", "French"), ("de", "German"), ("es", "Spanish"),
                ("it", "Italian"), ("pt", "Portuguese"), ("nl", "Dutch"), ("tr", "Turkish"), ("ur", "Urdu"),
                ("hi", "Hindi"), ("zh", "Chinese"), ("ja", "Japanese"), ("ko", "Korean"), ("ru", "Russian"),
            },
            S.SpeechLanguage, value => S.SpeechLanguage = value),
            "Arabic is chosen with the EN/ع button on the floating bar, Space while recording, or your keyboard."),
        Ui.Row("Translate to English", Switch(S.TranslateToEnglish, on => S.TranslateToEnglish = on),
            "Say it in another language and get English. Not for the Arabic button's model."));

    // MARK: - Audio

    private FrameworkElement Audio()
    {
        var devices = new List<(string Value, string Title)> { ("", "Default") };
        try
        {
            devices.AddRange(AudioCapture.ListInputDevices().Select(d => (d.Id, d.Name)));
        }
        catch (System.Runtime.InteropServices.COMException ex)
        {
            Log.Audio.Error("Cannot list microphones", ex);
        }
        return Ui.Section("AUDIO",
            Ui.Row("Microphone", Choice(devices, S.MicrophoneDeviceId ?? "",
                value => S.MicrophoneDeviceId = value.Length == 0 ? null : value)),
            Ui.Row("Mute speakers while recording", Switch(S.MuteWhileRecording, on => S.MuteWhileRecording = on)),
            Ui.Row("Sounds", Switch(S.SoundEnabled, on => S.SoundEnabled = on)),
            Ui.Row("Skip silence", Switch(S.VadEnabled, on => S.VadEnabled = on)));
    }

    // MARK: - Writing

    private FrameworkElement Writing() => Ui.Section("WRITING",
        Ui.Row("Clean up transcripts", Switch(S.CleanupEnabled, on => S.CleanupEnabled = on),
            "Spacing, punctuation and spoken corrections such as “sorry, I mean”. The dictionary works either way."),
        Ui.Row("Remove filler words", Switch(S.RemoveFillerWords, on => S.RemoveFillerWords = on)),
        Ui.Row("Learn from corrections", Switch(S.LearnFromCorrectionsEnabled, on => S.LearnFromCorrectionsEnabled = on),
            "After a dictation, if you correct a word by hand, offers to add it to the dictionary."));

    // MARK: - Online model

    private FrameworkElement Online()
    {
        var url = Line(S.OnlineUrl, "https://…/v1/", value => S.OnlineUrl = value);
        var model = Line(S.OnlineModelName, "Model name", value => S.OnlineModelName = value);
        var key = new PasswordBox
        {
            MinWidth = 300,
            PlaceholderText = L.T(OnlineModel.Key is { Length: > 0 } ? "Saved" : "Paste your key"),
        };
        key.PasswordChanged += (_, _) =>
        {
            if (key.Password.Trim().Length > 0) OnlineModel.Key = key.Password.Trim();
        };

        var status = Ui.Own("", "DSHintStyle");
        var test = Ui.Button("Test", () => { });
        test.Click += async (_, _) =>
        {
            status.Text = L.T("Checking…");
            try
            {
                await OnlineModel.CompleteAsync("Reply with the single word OK.", "Are you there?", 0, 16, CancellationToken.None);
                status.Text = L.T("It works.");
            }
            catch (Exception ex)
            {
                status.Text = ex.Message;
            }
        };
        var remove = Ui.Link("Remove key", () =>
        {
            OnlineModel.Key = "";
            Build();
        });

        var provider = Choice(
            new[]
            {
                (OnlineProvider.Gemini, "Google Gemini"), (OnlineProvider.OpenAI, "OpenAI"),
                (OnlineProvider.Anthropic, "Anthropic"), (OnlineProvider.Other, "Other (OpenAI style)"),
            },
            S.OnlineProvider, value =>
            {
                if (S.OnlineProvider == value) return;
                S.OnlineProvider = value;
                S.OnlineUrl = url.Text = OnlineModel.DefaultUrl(value);
                S.OnlineModelName = model.Text = OnlineModel.DefaultModel(value);
                // A key belongs to one provider and must never be sent to another.
                OnlineModel.Key = "";
                key.PlaceholderText = L.T("Paste your key");
            });

        var intro = Ui.Hint("Optional, with your own key. The text you rewrite or polish is sent to the provider you choose. Your voice never leaves this PC.");
        intro.Margin = new Thickness(16, 10, 16, 10);

        var testRow = Ui.Column(4, Ui.Line(test, remove), status);
        testRow.Margin = new Thickness(16, 8, 16, 12);

        return Ui.Section("ONLINE MODEL",
            intro,
            Ui.Row("Provider", provider),
            Ui.Row("Address", url),
            Ui.Row("Model", model),
            Ui.Row("API key", key),
            testRow,
            Ui.Row("Smart cleanup", Switch(S.SmartCleanup, on => S.SmartCleanup = on),
                "Lets the model punctuate and format instead of the built-in rules."),
            Ui.Row("Polish writing", Switch(S.PolishWriting, on => S.PolishWriting = on),
                "With smart cleanup: also fixes grammar and wording."),
            Ui.Row("Check “When it fits” words", Switch(S.CheckWhenItFits, on => S.CheckWhenItFits = on)),
            Ui.Row("Rewrite selected text with Ctrl + Alt + R", Switch(S.RewriteShortcut, on => S.RewriteShortcut = on)));
    }

    // MARK: - History

    private FrameworkElement History()
    {
        var limit = new NumberBox
        {
            Value = S.HistoryLimit,
            Minimum = 1,
            Maximum = 1000,
            Width = 140,
            SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Inline,
        };
        limit.ValueChanged += (_, e) =>
        {
            if (!double.IsNaN(e.NewValue)) Save(() => S.HistoryLimit = (int)e.NewValue);
        };
        return Ui.Section("HISTORY",
            Ui.Row("History limit", limit, "The most transcripts to keep."),
            Ui.Row("Delete transcripts after", Choice(
                new[]
                {
                    (AutoDeleteInterval.Never, "Never"), (AutoDeleteInterval.OneDay, "1 day"),
                    (AutoDeleteInterval.ThreeDays, "3 days"), (AutoDeleteInterval.SevenDays, "7 days"),
                    (AutoDeleteInterval.ThirtyDays, "30 days"),
                },
                S.AutoDeleteInterval, value => S.AutoDeleteInterval = value)));
    }

    // MARK: - About

    private FrameworkElement About()
    {
        var version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "";
        return Ui.Section("ABOUT",
            Ui.Row("Start with Windows", Ui.Toggle(Startup.IsEnabled, on => Startup.IsEnabled = on),
                "Shush waits by the clock. Closing its window keeps it there; Quit is in the icon's menu."),
            Ui.Row("Check for new versions", Switch(S.CheckForUpdates, on => S.CheckForUpdates = on)),
            Ui.Row("Show what's new after an update", Switch(S.ShowWhatsNew, on => S.ShowWhatsNew = on)),
            Ui.Row("Version", Ui.Line(
                Ui.Link("What's new", () => _ = App.ShowWhatsNewAsync(XamlRoot)),
                Ui.Own("v" + version, "DSHintStyle"))),
            Ui.Row("Website", Ui.Button("Visit website", () => Open("https://www.tamersolieman.com"))),
            Ui.Row("Data folder", Ui.Button("Open", () => Open(RunLog.Directory))));
    }

    private static void Open(string target) => Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
}
