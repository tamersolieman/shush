using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Shush.Core.Support;

namespace Shush.App;

/// <summary>
/// The Arabic interface: English text in, Arabic out when Arabic is chosen. Screens written in
/// XAML keep their English and are translated once they have loaded.
/// </summary>
internal static partial class L
{
    public static bool IsArabic => Settings.Shared.ArabicInterface;

    public static FlowDirection Direction => IsArabic ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;

    public static string T(string english) => IsArabic && Arabic.TryGetValue(english, out var arabic) ? arabic : english;

    /// <summary>Translates the fixed text under <paramref name="element"/>.</summary>
    public static void Apply(DependencyObject element)
    {
        if (!IsArabic) return;
        switch (element)
        {
            case TextBlock text when Arabic.TryGetValue(text.Text, out var words):
                text.Text = words;
                break;
            case TextBox box when Arabic.TryGetValue(box.PlaceholderText, out var hint):
                box.PlaceholderText = hint;
                break;
            case ContentControl { Content: string content } control when Arabic.TryGetValue(content, out var label):
                control.Content = label;
                break;
        }
        if (element is ComboBox combo)
        {
            foreach (var item in combo.Items.OfType<ComboBoxItem>()) Apply(item);
        }
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(element); i++)
        {
            Apply(VisualTreeHelper.GetChild(element, i));
        }
    }
}
