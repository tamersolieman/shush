using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Shush.App.Pages;
using Shush.Core.Support;

namespace Shush.App;

/// <summary>
/// The app's main window — a persistent left sidebar (NavigationView) plus a content Frame,
/// mirroring MainWindow.swift's structure: Dashboard, Transcripts, Dictionary and Settings
/// all live behind the same sidebar nav rather than Settings being a separate window.
/// </summary>
public sealed partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
        Title = "Shush";
        AppWindow.SetIcon(System.IO.Path.Combine(AppContext.BaseDirectory, "Assets", "Shush.ico"));

        ApplyAppearance();
        NavFrame.Navigate(typeof(DashboardPage));

        Settings.Changed += Settings_Changed;
        Closed += (_, _) => Settings.Changed -= Settings_Changed;
    }

    internal static readonly Type[] Pages = [typeof(DashboardPage), typeof(TranscriptsPage), typeof(DictionaryPage), typeof(SettingsPage)];

    /// <summary>Used by the build's self-test and screenshots.</summary>
    internal void Open(Type page)
    {
        NavView.SelectedItem = NavView.MenuItems[Array.IndexOf(Pages, page)];
        if (NavFrame.CurrentSourcePageType != page) throw new InvalidOperationException($"{page.Name} did not open");
    }

    internal void OpenEveryPage()
    {
        foreach (var page in Pages) Open(page);
    }

    /// <summary>
    /// Settings.Changed can fire from a background thread in principle (see its own doc
    /// comment) — marshal before touching Content/RequestedTheme, same as every other
    /// cross-thread event this codebase subscribes to.
    /// </summary>
    private void Settings_Changed() => DispatcherQueue.TryEnqueue(ApplyAppearance);

    /// <summary>
    /// Settings.Appearance (System/Light/Dark) overrides the OS theme the same way the Swift
    /// window root's <c>.preferredColorScheme(settings.appearance.colorScheme)</c> did.
    /// Setting RequestedTheme on the root element cascades to every ThemeResource lookup
    /// below it — including DesignSystem.xaml's Light/Dark ThemeDictionaries — so this is the
    /// one place the override needs to be applied. Re-run on every Settings.Changed (not just
    /// at construction) so switching the Appearance dropdown in Settings takes effect live
    /// instead of requiring an app restart.
    /// </summary>
    private void ApplyAppearance()
    {
        if (Content is not FrameworkElement root) return;

        root.RequestedTheme = Settings.Shared.Appearance switch
        {
            AppearanceMode.Light => ElementTheme.Light,
            AppearanceMode.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
    }

    private void NavView_SelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (args.SelectedItem is not NavigationViewItem item) return;

        NavFrame.Navigate(item.Tag switch
        {
            "dashboard" => typeof(DashboardPage),
            "transcripts" => typeof(TranscriptsPage),
            "dictionary" => typeof(DictionaryPage),
            "settings" => typeof(SettingsPage),
            _ => throw new InvalidOperationException($"Unknown navigation item tag: {item.Tag}"),
        });
    }
}
