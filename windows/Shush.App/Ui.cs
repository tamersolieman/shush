using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Shush.App;

/// <summary>The few shapes the screens built in code are made of, so they match the XAML ones.</summary>
internal static class Ui
{
    private static Style Style(string key) => (Style)Application.Current.Resources[key];

    public static TextBlock Text(string text, string style = "DSLabelStyle") =>
        new() { Text = L.T(text), Style = Style(style), TextReadingOrder = TextReadingOrder.DetectFromContent };

    /// <summary>The user's own words: never translated.</summary>
    public static TextBlock Own(string text, string style = "DSLabelStyle") =>
        new() { Text = text, Style = Style(style), TextReadingOrder = TextReadingOrder.DetectFromContent };

    public static TextBlock Hint(string text) => Text(text, "DSHintStyle");

    public static Border Divider() => new() { Style = Style("DSDividerStyle") };

    public static StackPanel Column(double spacing, params UIElement[] children)
    {
        var panel = new StackPanel { Spacing = spacing };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    public static StackPanel Line(params UIElement[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    /// <summary>A label on the left, its control on the right, an optional explanation below.</summary>
    public static StackPanel Row(string label, FrameworkElement control, string? hint = null)
    {
        var grid = new Grid { MinHeight = 52, Padding = new Thickness(16, 4, 16, 4), ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var text = Text(label);
        text.VerticalAlignment = VerticalAlignment.Center;
        control.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(control, 1);
        grid.Children.Add(text);
        grid.Children.Add(control);
        var row = Column(0, grid);
        if (hint is not null)
        {
            var below = Hint(hint);
            below.Margin = new Thickness(16, 0, 16, 12);
            row.Children.Add(below);
        }
        return row;
    }

    /// <summary>A titled card of rows, divided.</summary>
    public static Border Section(string title, params FrameworkElement[] rows)
    {
        var header = Text(title, "DSHeaderStyle");
        header.Margin = new Thickness(16, 14, 16, 0);
        var panel = Column(0, header);
        for (var i = 0; i < rows.Length; i++)
        {
            if (i > 0) panel.Children.Add(Divider());
            panel.Children.Add(rows[i]);
        }
        return new Border { Style = Style("DSCardStyle"), Padding = new Thickness(0), Child = panel };
    }

    public static Border Card(UIElement child) => new() { Style = Style("DSCardStyle"), Child = child };

    public static ToggleSwitch Toggle(bool on, Action<bool> changed)
    {
        var toggle = new ToggleSwitch { IsOn = on, OnContent = "", OffContent = "", MinWidth = 0 };
        toggle.Toggled += (_, _) => changed(toggle.IsOn);
        return toggle;
    }

    public static Button Button(string text, Action clicked, string style = "DSSecondaryButtonStyle")
    {
        var button = new Button { Content = L.T(text), Style = Style(style) };
        button.Click += (_, _) => clicked();
        return button;
    }

    public static Button Primary(string text, Action clicked) => Button(text, clicked, "DSPrimaryButtonStyle");
    public static Button Link(string text, Action clicked) => Button(text, clicked, "DSLinkButtonStyle");

    public static TextBox Field(string value, string placeholder, bool multiline = false) => new()
    {
        Text = value,
        PlaceholderText = L.T(placeholder),
        AcceptsReturn = multiline,
        TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
        MinHeight = multiline ? 84 : 32,
        TextReadingOrder = TextReadingOrder.DetectFromContent,
    };

    public static ContentDialog Dialog(XamlRoot root, string title, UIElement content, string? primary, string close)
    {
        var dialog = new ContentDialog
        {
            XamlRoot = root,
            Title = L.T(title),
            Content = new ScrollViewer { Content = content, MaxHeight = 520 },
            CloseButtonText = L.T(close),
            DefaultButton = ContentDialogButton.None,
            FlowDirection = L.Direction,
        };
        if (primary is not null) dialog.PrimaryButtonText = L.T(primary);
        if (root.Content is FrameworkElement element) dialog.RequestedTheme = element.RequestedTheme;
        return dialog;
    }
}
