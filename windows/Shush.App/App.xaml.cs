using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media.Imaging;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;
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
        var arguments = Environment.GetCommandLineArgs();
        var shots = Array.IndexOf(arguments, "--screenshots");
        if (shots >= 0)
        {
            Dictation = new DictationController(
                makeEngine: arabic => arabic ? new TinyAsrEngine() : new WhisperEngine(),
                makeCorrector: () => DictionaryStore.Shared.Corrector);
            _ = ScreenshotsAsync(arguments[shots + 1]);
            return;
        }
        var arabic = Array.IndexOf(arguments, "--arabic-test");
        if (arabic >= 0)
        {
            _ = ArabicTestAsync(arguments[arabic + 1]);
            return;
        }
        if (arguments.Contains("--self-test"))
        {
            // Every screen has to load, not just the first: a broken one only fails when opened.
            Dictation = new DictationController(
                makeEngine: arabic => arabic ? new TinyAsrEngine() : new WhisperEngine(),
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
            makeEngine: arabic => arabic ? new TinyAsrEngine()
                : Settings.Shared.Engine == SpeechEngineChoice.Whisper ? new WhisperEngine()
                : new WindowsSpeechEngine(),
            makeCorrector: () => DictionaryStore.Shared.Corrector);

        _window = new MainWindow();
        _window.Closed += MainWindow_Closed;
        _window.Activate();

        _hud = new HudWindow(Dictation);

        Dictation.Activate();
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
    /// Run by the GitHub build: downloads the Arabic model and hears a recording with it, fed in
    /// the small pieces a microphone gives.
    /// </summary>
    private static async Task ArabicTestAsync(string wav)
    {
        try
        {
            await ArabicModel.InstallAsync(_ => { });
            using var reader = new NAudio.Wave.AudioFileReader(wav);
            var resampled = new NAudio.Wave.SampleProviders.WdlResamplingSampleProvider(reader, 16_000);
            var engine = new TinyAsrEngine();
            var text = "";
            var live = 0;
            var watch = System.Diagnostics.Stopwatch.StartNew();
            var consume = Task.Run(async () =>
            {
                await foreach (var chunk in engine.StartAsync(CancellationToken.None))
                {
                    text = chunk.Text;
                    if (!chunk.IsFinal) live++;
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
            }
            await engine.FinishAsync();
            await consume;
            Log.Speech.Info($"Arabic test: {total / 16000.0:0.0}s of audio in {watch.Elapsed.TotalSeconds:0.0}s, {live} live updates: {text}");
            Environment.Exit(text.Any(c => c is >= '\u0621' and <= '\u064A') ? 0 : 1);
        }
        catch (Exception ex)
        {
            Log.Speech.Error("Arabic test failed", ex);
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
