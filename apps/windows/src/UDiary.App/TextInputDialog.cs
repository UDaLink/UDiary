using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace UDiary.Windows;

public sealed class TextInputDialog : ContentDialog
{
    private readonly TextBox _box;

    public TextInputDialog(string title, string placeholder, string initial = "")
    {
        Title = title;
        PrimaryButtonText = "确定";
        CloseButtonText = "取消";
        DefaultButton = ContentDialogButton.Primary;
        _box = new TextBox
        {
            Header = placeholder,
            Text = initial,
            SelectionStart = initial.Length,
        };
        Content = new StackPanel
        {
            Width = 340,
            Spacing = 8,
            Children = { _box },
        };
        Opened += (_, _) =>
        {
            _box.Focus(FocusState.Programmatic);
            _box.SelectAll();
        };
    }

    public string Value => _box.Text.Trim();
}
