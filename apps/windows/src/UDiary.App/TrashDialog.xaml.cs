using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using UDiary.Core.Domain;

namespace UDiary.Windows;

public sealed partial class TrashDialog : ContentDialog
{
    private readonly AppModel _model;

    public TrashDialog(AppModel model)
    {
        InitializeComponent();
        _model = model;
        _model.LoadTrash();
        TrashList.ItemsSource = _model.TrashEntries;
        UpdateEmpty();
    }

    private void UpdateEmpty()
    {
        EmptyText.Visibility = _model.TrashEntries.Count == 0
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void Restore_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not DiaryEntry entry) return;
        _model.RestoreFromTrash(entry.Id);
        UpdateEmpty();
    }

    private async void DeleteForever_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not DiaryEntry entry) return;
        var dialog = new ContentDialog
        {
            Title = "彻底删除这篇日记？",
            Content = "这一步无法撤销。",
            PrimaryButtonText = "彻底删除",
            CloseButtonText = "取消",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        _model.PermanentlyDelete(entry.Id);
        UpdateEmpty();
    }
}
