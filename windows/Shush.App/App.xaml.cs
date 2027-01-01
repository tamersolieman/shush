using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media.Imaging;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;
using Shush.Core.Core;
using Shush.Core.Support;
using Shush.Core.Sync;
using Shush.Core.Transcription;
using Whisper.net;
using Whisper.net.Ggml;

namespace Shush.App;

/// <summary>
/// Application entry point. Windows App SDK's XAML compiler generates the actual
/// <c>Main()</c>/<c>[STAThread]</c> plumbing (and, for this unpackaged+self-contained project,
/// the Windows App SDK bootstrapper call) from <c>WindowsPackageType=None</c> — nothing to
/// author here beyond <see cref="OnLaunched"/>.
///
/// Owns the single <see cref="DictationController"/> for the process's whole lifetime —
/// mirrors the macOS app delegate constructing one <c>DictationController</c> and handing it
/// to <c>MainWindow</c>/<c>HUDPanel</c>. Exposed as a static <see cref="Dictation"/> accessor
/// (same singleton-field convention as <c>Settings.Shared</c>/<c>DictionaryStore.Shared</c>)
/// rather than threaded through constructors, since it — like those — has exactly one instance
/// for the app's lifetime and half the app's pages need to reach it. Construction lives here
/// rather than being a lazily-initialized static on the controller itself because activation
/// is genuinely an app-lifecycle concern: it must happen only after the main window is up, and
/// must be torn down on the main window's Closed.
/// </summary>
public partial class App : Application
{
    private MainWindow? _window;
    private HudWindow? _hud;
    private TrayIcon? _tray;
    private bool _quitting;
    private static Mutex? _single;
    private const string ShowSignal = "ShushShowWindow";

    public static DictationController Dictation { get; private set; } = null!;
    internal static Window? MainWindowInstance { get; private set; }
    internal static nint MainWindowHandle =>
        MainWindowInstance is { } window ? WinRT.Interop.WindowNative.GetWindowHandle(window) : 0;

    public App()
    {
        InitializeComponent();

        // Logs the full exception (type/message/stack trace) before the process dies, rather
        // than leaving only a cryptic Windows Event Log entry (faulting module + offset, no
        // managed detail) to diagnose after the fact — see CLAUDE.md's crash-diagnosis section
        // for how much guesswork that alone required for two real bugs this session.
        UnhandledException += (_, e) =>
            Log.App.Error("Unhandled exception on UI thread (WinUI)", e.Exception);
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
            Log.App.Error($"Unhandled exception (AppDomain, terminating={e.IsTerminating}): {e.ExceptionObject}");
        TaskScheduler.UnobservedTaskException += (_, e) =>
        {
            Log.App.Error("Unobserved task exception", e.Exception);
            e.SetObserved();
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Log.App.Info("Shush.App launching");
        var arguments = Environment.GetCommandLineArgs();
        var shots = Array.IndexOf(arguments, "--screenshots");
        if (shots >= 0)
        {
            Dictation = new DictationController(
                makeEngine: arabic => arabic ? TinyAsrEngine.Arabic() : new LivePreviewEngine(new WhisperEngine()),
                makeCorrector: () => DictionaryStore.Shared.Corrector);
            _ = ScreenshotsAsync(arguments[shots + 1]);
            return;
        }
        var speech = Array.IndexOf(arguments, "--speech-test");
        if (speech >= 0)
        {
            _ = SpeechTestAsync(arguments[speech + 1], arguments[speech + 2] == "ar");
            return;
        }
        if (arguments.Contains("--self-test"))
        {
            // Every screen has to load, not just the first: a broken one only fails when opened.
            Dictation = new DictationController(
                makeEngine: arabic => arabic ? TinyAsrEngine.Arabic() : new LivePreviewEngine(new WhisperEngine()),
                makeCorrector: () => DictionaryStore.Shared.Corrector);
            var window = new MainWindow();
            window.Activate();
            window.OpenEveryPage();
            _ = new HudWindow(Dictation);
            Log.App.Info("Self-test: every screen loaded");
            _ = SelfTestAsync();
            return;
        }

        // A second start only brings the first one's window forward: two copies would both
        // answer the shortcut.
        _single = new Mutex(true, "ShushRunning", out var first);
        if (!first)
        {
            if (EventWaitHandle.TryOpenExisting(ShowSignal, out var signal)) signal.Set();
            Environment.Exit(0);
        }

        Dictation = new DictationController(
            makeEngine: arabic => arabic ? TinyAsrEngine.Arabic()
                : Settings.Shared.Engine == SpeechEngineChoice.Whisper
                    ? new LivePreviewEngine(new WhisperEngine(ModelSize))
                    : new WindowsSpeechEngine(),
            makeCorrector: () => DictionaryStore.Shared.Corrector);

        _window = new MainWindow();
        MainWindowInstance = _window;
        // Closing the window leaves Shush by the clock; Quit is in the icon's menu.
        _window.AppWindow.Closing += (window, e) =>
        {
            if (_quitting) return;
            e.Cancel = true;
            window.Hide();
        };
        _window.Closed += MainWindow_Closed;
        if (!arguments.Contains("--background")) _window.Activate();

        var queue = _window.DispatcherQueue;
        var show = new EventWaitHandle(false, EventResetMode.AutoReset, ShowSignal);
        ThreadPool.RegisterWaitForSingleObject(
            show, (_, _) => queue.TryEnqueue(ShowMainWindow), null, Timeout.Infinite, executeOnlyOnce: false);

        _tray = new TrayIcon(
            Path.Combine(AppContext.BaseDirectory, "Assets", "Shush.ico"),
            [(L.T("Open Shush"), ShowMainWindow), (L.T("Quit"), Quit)],
            ShowMainWindow);

        _hud = new HudWindow(Dictation);

        Dictation.StateChanged += () => queue.TryEnqueue(() =>
        {
            if (Dictation.State != DictationController.DictationState.Starting) return;
            CorrectionWatcher.Cancel();
            Notices.Dismiss();
        });
        Dictation.Typed += text =>
        {
            if (!Settings.Shared.LearnFromCorrectionsEnabled) return;
            CorrectionWatcher.Observe(text, correction => queue.TryEnqueue(() => Notices.Correction(correction)));
        };
        Dictation.FitsApplied += Notices.Fit;
        // The preview never has the keyboard, so Escape reaches it through the shortcut hook.
        Dictation.Escaped += () => queue.TryEnqueue(RewriteWindow.Close);
        Dictation.RewriteRequested += () => queue.TryEnqueue(() => _ = RewriteWindow.OpenAsync());

        Dictation.Activate();
        RunLog.EnforceRetention();
        SyncEngine.Shared.Start();
        _ = FetchPreviewModelAsync();
        if (Settings.Shared.AccurateModel) _ = FetchAccurateModelAsync();
        if (Settings.Shared.CheckForUpdates) _ = CheckForUpdatesAsync();
        ShowWhatsNewAfterUpdate();
    }

    private static GgmlType ModelSize =>
        Settings.Shared.AccurateModel && File.Exists(ModelPath(GgmlType.Small)) ? GgmlType.Small : GgmlType.Base;

    private static string ModelPath(GgmlType type) => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "Shush", "models", $"ggml-{type.ToString().ToLowerInvariant()}.bin");

    /// <summary>The larger model, fetched in the background; "Base" is used until it is here.</summary>
    internal static async Task FetchAccurateModelAsync()
    {
        try
        {
            await Task.Run(() => WhisperEngine.EnsureModelAsync(GgmlType.Small));
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Accurate model download failed", ex);
        }
    }

    private void ShowMainWindow()
    {
        _window!.AppWindow.Show();
        _window.Activate();
    }

    private void Quit()
    {
        _quitting = true;
        _window!.Close();
    }

    /// <summary>Checks now, then once a day.</summary>
    private async Task CheckForUpdatesAsync()
    {
        var current = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version ?? new Version(1, 0, 0);
        var told = "";
        while (!_quitting)
        {
            if (await UpdateChecker.NewerThanAsync(current) is { } latest && latest != told)
            {
                told = latest;
                _window!.ShowUpdate(latest);
                _tray?.Notify("Shush", L.IsArabic ? $"يتوفر إصدار {latest}" : $"Version {latest} is available");
            }
            await Task.Delay(TimeSpan.FromDays(1));
        }
    }

    private void ShowWhatsNewAfterUpdate()
    {
        var version = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "";
        var settings = Settings.Shared;
        if (settings.LastRunVersion == version) return;
        settings.LastRunVersion = version;
        settings.Save();
        if (!settings.ShowWhatsNew) return;
        var root = (FrameworkElement)_window!.Content;
        root.Loaded += (_, _) => _ = ShowWhatsNewAsync(root.XamlRoot);
    }

    internal static async Task ShowWhatsNewAsync(Microsoft.UI.Xaml.XamlRoot root)
    {
        var notes = Ui.Column(8,
            Ui.Text("Dictation in Arabic and English, with the words showing as you speak."),
            Ui.Text("Cleanup, spoken corrections, snippets and a dictionary that fixes what it mishears."),
            Ui.Text("Fix a word, check grammar, and rewrite selected text with Ctrl + Alt + R."),
            Ui.Text("An Arabic interface, Google Drive sync with your Mac, and an icon by the clock."));
        await Ui.Dialog(root, "What's new", notes, null, "OK").ShowAsync();
    }

    /// <summary>The model behind the live English words, fetched quietly if it is missing.</summary>
    private static async Task FetchPreviewModelAsync()
    {
        try
        {
            await Task.Run(() => SpeechModel.EnglishPreview.InstallAsync(_ => { }));
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Live preview model download failed", ex);
        }
    }

    /// <summary>
    /// Run by the GitHub build: a picture of every screen, so the design can be looked at
    /// without a Windows PC.
    /// </summary>
    private async Task ScreenshotsAsync(string folder)
    {
        try
        {
            Directory.CreateDirectory(folder);
            var window = new MainWindow();
            window.AppWindow.Resize(new Windows.Graphics.SizeInt32(1100, 900));
            window.Activate();
            var root = (FrameworkElement)window.Content;
            foreach (var theme in new[] { ElementTheme.Light, ElementTheme.Dark })
            {
                root.RequestedTheme = theme;
                foreach (var page in MainWindow.Pages)
                {
                    window.Open(page);
                    await Task.Delay(1500);
                    await SaveAsync(root, Path.Combine(folder, $"{page.Name}-{theme}.png"));
                }
            }

            // The Arabic interface, without saving the choice.
            Settings.Shared.ArabicInterface = true;
            root.RequestedTheme = ElementTheme.Light;
            window.Relocalize();
            foreach (var page in MainWindow.Pages)
            {
                window.Open(MainWindow.Pages[0]);
                window.Open(page);
                await Task.Delay(1500);
                await SaveAsync(root, Path.Combine(folder, $"{page.Name}-Arabic.png"));
            }
            Settings.Shared.ArabicInterface = false;

            var hud = new HudWindow(Dictation);
            hud.ShowSample();
            await Task.Delay(1500);
            await SaveAsync((FrameworkElement)hud.Content, Path.Combine(folder, "Hud.png"));
            Environment.Exit(0);
        }
        catch (Exception ex)
        {
            Log.App.Error("Screenshots failed", ex);
            Environment.Exit(1);
        }
    }

    private static async Task SaveAsync(FrameworkElement element, string path)
    {
        var bitmap = new RenderTargetBitmap();
        await bitmap.RenderAsync(element);
        var pixels = (await bitmap.GetPixelsAsync()).ToArray();
        using var stream = new InMemoryRandomAccessStream();
        var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, stream);
        encoder.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied,
            (uint)bitmap.PixelWidth, (uint)bitmap.PixelHeight, 96, 96, pixels);
        await encoder.FlushAsync();
        using var file = File.Create(path);
        await stream.AsStreamForRead().CopyToAsync(file);
    }

    /// <summary>
    /// Run by the GitHub build: downloads a language's model and hears a recording with it, fed
    /// in the small pieces a microphone gives, at the speed it gives them.
    /// </summary>
    private static async Task SpeechTestAsync(string wav, bool arabic)
    {
        try
        {
            await (arabic ? SpeechModel.Arabic : SpeechModel.EnglishPreview).InstallAsync(_ => { });
            using var reader = new NAudio.Wave.AudioFileReader(wav);
            var resampled = new NAudio.Wave.SampleProviders.WdlResamplingSampleProvider(reader, 16_000);
            ITranscriptionEngine engine = arabic ? TinyAsrEngine.Arabic() : new LivePreviewEngine(new WhisperEngine());
            var text = "";
            var shown = "";
            var live = 0;
            var watch = System.Diagnostics.Stopwatch.StartNew();
            var consume = Task.Run(async () =>
            {
                await foreach (var chunk in engine.StartAsync(CancellationToken.None))
                {
                    text = chunk.Text;
                    if (!chunk.IsFinal) (live, shown) = (live + 1, chunk.Text);
                }
            });
            var samples = new float[1600];
            var total = 0;
            int read;
            while ((read = resampled.Read(samples, 0, samples.Length)) > 0)
            {
                var pcm = new byte[read * 2];
                for (var i = 0; i < read; i++)
                {
                    BitConverter.TryWriteBytes(pcm.AsSpan(i * 2), (short)(Math.Clamp(samples[i], -1f, 1f) * 32767));
                }
                await engine.FeedAsync(new Shush.Core.Core.AudioChunk(pcm, 16_000));
                total += read;
                await Task.Delay(100);
            }
            await engine.FinishAsync();
            await consume;
            Log.Speech.Info($"Speech test ({(arabic ? "ar" : "en")}): {total / 16000.0:0.0}s of audio in {watch.Elapsed.TotalSeconds:0.0}s, {live} live updates, last live: {shown}, final: {text}");
            var heard = arabic ? text.Any(c => c is >= '\u0621' and <= '\u064A') : text.Contains("meeting", StringComparison.OrdinalIgnoreCase);
            Environment.Exit(heard && live > 0 ? 0 : 1);
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Speech test failed", ex);
            Environment.Exit(1);
        }
    }

    /// <summary>
    /// Run by the GitHub build on the installed app: loading a Whisper model proves the native
    /// speech libraries are found. Exit code 0 means they are.
    /// </summary>
    private static async Task SelfTestAsync()
    {
        try
        {
            var model = await WhisperEngine.EnsureModelAsync(GgmlType.Tiny);
            using var factory = WhisperFactory.FromPath(model);
            using var processor = factory.CreateBuilder().Build();
            var harper = Shush.Core.Grammar.HarperClient.Shared
                ?? throw new InvalidOperationException("The grammar checker is missing");
            var flags = await harper.CheckAsync("This is an test of the checker.", ["Shush"]);
            harper.Dispose();
            Log.App.Info($"Grammar: {flags.Count} problem(s), fixes: {string.Join(", ", flags.SelectMany(f => f.Fixes).Select(f => f.Text))}");
            if (flags.Count == 0) throw new InvalidOperationException("The grammar checker found nothing");
            Environment.Exit(0);
        }
        catch (Exception ex)
        {
            Log.App.Error("Self-test failed", ex);
            Environment.Exit(1);
        }
    }

    private void MainWindow_Closed(object sender, WindowEventArgs args)
    {
        Dictation.Deactivate();
        Dictation.Dispose();
        Notices.Dismiss();
        RewriteWindow.Close();
        _tray?.Dispose();
        _hud?.Close();
        Environment.Exit(0);
    }
}
