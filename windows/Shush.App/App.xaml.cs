using Microsoft.UI.Xaml;
using Shush.Core.Core;
using Shush.Core.Support;
using Shush.Core.Transcription;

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
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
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

    private void MainWindow_Closed(object sender, WindowEventArgs args)
    {
        Dictation.Deactivate();
        Dictation.Dispose();
        _hud?.Close();
    }
}
