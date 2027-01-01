using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Shush.App.Pages;

/// <summary>The shape the three list screens share: a title bar, a search row, rows that scroll.</summary>
internal sealed class ListLayout
{
    public TextBox Search { get; }
    public StackPanel Actions { get; } = Ui.Line();
    public TextBlock Footer { get; } = Ui.Own("", "DSHintStyle");
    private readonly StackPanel _rows = Ui.Column(12);

    public ListLayout(Grid host, string title, string search, Action filter)
    {
        var page = new Grid { Margin = new Thickness(32), RowSpacing = 16, ColumnSpacing = 12 };
        page.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        page.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        foreach (var height in new[] { GridLength.Auto, GridLength.Auto, new GridLength(1, GridUnitType.Star), GridLength.Auto })
        {
            page.RowDefinitions.Add(new RowDefinition { Height = height });
        }

        Search = Ui.Field("", search);
        Search.TextChanged += (_, _) => filter();
        var scroll = new ScrollViewer { Content = _rows };

        void Put(FrameworkElement element, int row, int column, int span)
        {
            Grid.SetRow(element, row);
            Grid.SetColumn(element, column);
            Grid.SetColumnSpan(element, span);
            page.Children.Add(element);
        }
        Put(Ui.Text(title, "DSTitleStyle"), 0, 0, 2);
        Put(Search, 1, 0, 1);
        Put(Actions, 1, 1, 1);
        Put(scroll, 2, 0, 2);
        Put(Footer, 3, 0, 2);
        host.Children.Clear();
        host.Children.Add(page);
    }

    public void Show(IEnumerable<UIElement> rows, string emptyTitle, string emptyDetail)
    {
        _rows.Children.Clear();
        foreach (var row in rows) _rows.Children.Add(row);
        if (_rows.Children.Count > 0) return;
        var empty = Ui.Column(4, Ui.Text(emptyTitle), Ui.Hint(emptyDetail));
        empty.HorizontalAlignment = HorizontalAlignment.Center;
        empty.Margin = new Thickness(0, 60, 0, 0);
        _rows.Children.Add(empty);
    }

    /// <summary>A card with text on the left and small controls on the right.</summary>
    public static Border Row(UIElement text, params UIElement[] controls)
    {
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var right = Ui.Line(controls);
        right.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(right, 1);
        grid.Children.Add(text);
        grid.Children.Add(right);
        return Ui.Card(grid);
    }
}
