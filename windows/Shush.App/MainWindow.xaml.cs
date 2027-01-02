using System.Diagnostics;
using System.Reflection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Shush.App.Pages;
using Shush.Core.Support;

namespace Shush.App;

/// <summary>
/// The app's main window — a persistent left sidebar (NavigationView) plus a content Frame,
/// mirroring MainWindow.swift's structure: every screen lives behind the same sidebar nav.
/// </summary>
public sealed partial class MainWindow : Window
{
    /// <summary>The menu's English titles, kept so the language can be changed back.</summary>
    private readonly List<string> _titles;

    public MainWindow()
    {
        InitializeComponent();
        Title = "Shush";
        AppWindow.SetIcon(System.IO.Path.Combine(AppContext.BaseDirectory, "Assets", "Shush.ico"));
        _titles = NavView.MenuItems.Cast<NavigationViewItem>().Select(i => (string)i.Content).ToList();
        VersionButton.Content = "v" + Assembly.GetExecutingAssembly().GetName().Version?.ToString(3);

        ApplyAppearance();
        NavFrame.Navigated += (_, e) =>
        {
            // Screens written in XAML are translated once their controls exist.
            if (e.Content is Page page) page.Loaded += (_, _) => L.Apply(page);
        };
        Relocalize();

        Settings.Changed += Settings_Changed;
        Closed += (_, _) => Settings.Changed -= Settings_Changed;
    }

    internal static readonly Type[] Pages =
        [typeof(DashboardPage), typeof(TranscriptsPage), typeof(DictionaryPage), typeof(SnippetsPage), typeof(SettingsPage)];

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

    /// <summary>Applies the interface language to the menu and reloads the screen.</summary>
    internal void Relocalize()
    {
        ((FrameworkElement)Content).FlowDirection = L.Direction;
        var items = NavView.MenuItems.Cast<NavigationViewItem>().ToList();
        for (var i = 0; i < items.Count; i++) items[i].Content = L.T(_titles[i]);
        SignatureText.Text = L.T("by Tamer Solieman");
        ToolTipService.SetToolTip(VersionButton, L.T("What's new"));
        var current = NavFrame.CurrentSourcePageType ?? typeof(DashboardPage);
        NavFrame.Navigate(current);
    }

    internal void ShowUpdate(string version)
    {
        UpdateButton.Content = L.IsArabic ? $"يتوفر إصدار {version}" : $"Version {version} is available";
        UpdateButton.Visibility = Visibility.Visible;
    }

    private async void VersionButton_Click(object sender, RoutedEventArgs e)
    {
        // A window shows one dialog at a time, and a second request throws.
        if (VisualTreeHelper.GetOpenPopupsForXamlRoot(Content.XamlRoot).Any(p => p.Child is ContentDialog)) return;
        await App.ShowWhatsNewAsync(Content.XamlRoot);
    }

    private void UpdateButton_Click(object sender, RoutedEventArgs e) =>
        Process.Start(new ProcessStartInfo(UpdateChecker.DownloadLink) { UseShellExecute = true });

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
    /// below it — including DesignSystem.xaml's Light/Dark ThemeDictionaries.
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
            "snippets" => typeof(SnippetsPage),
            "settings" => typeof(SettingsPage),
            _ => throw new InvalidOperationException($"Unknown navigation item tag: {item.Tag}"),
        });
    }
}
