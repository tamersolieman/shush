using Microsoft.UI.Xaml;
using Shush.Core.Core;
using Shush.Core.Support;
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
    private Window? _window;
    private HudWindow? _hud;

    public static DictationController Dictation { get; private set; } = null!;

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
        if (Environment.GetCommandLineArgs().Contains("--self-test"))
        {
            // Every screen has to load, not just the first: a broken one only fails when opened.
            Dictation = new DictationController(
                makeEngine: () => new WhisperEngine(),
                makeCorrector: () => DictionaryStore.Shared.Corrector);
            var window = new MainWindow();
            window.Activate();
            window.OpenEveryPage();
            _ = new HudWindow(Dictation);
            Log.App.Info("Self-test: every screen loaded");
            _ = SelfTestAsync();
            return;
        }

        Dictation = new DictationController(
            makeEngine: () => Settings.Shared.Engine == SpeechEngineChoice.Whisper
                ? new WhisperEngine()
                : new WindowsSpeechEngine(),
            makeCorrector: () => DictionaryStore.Shared.Corrector);

        _window = new MainWindow();
        _window.Closed += MainWindow_Closed;
        _window.Activate();

        _hud = new HudWindow(Dictation);

        Dictation.Activate();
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
        _hud?.Close();
    }
}
