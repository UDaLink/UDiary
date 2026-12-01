using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using UDiary.Core.Domain;

namespace UDiary.Windows;

public sealed partial class TrashDialog : ContentDialog
{
    private readonly AppModel _model;
    private EntryId? _pendingDeleteId;
    private Button? _pendingDeleteButton;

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
        ResetPendingDelete();
        _model.RestoreFromTrash(entry.Id);
        UpdateEmpty();
    }

    private void DeleteForever_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not DiaryEntry entry) return;
        var button = sender as Button;

        // A second ContentDialog cannot be opened while this one is showing.
        // Use an inline two-step confirmation instead.
        if (_pendingDeleteId != entry.Id)
        {
            ResetPendingDelete();
            _pendingDeleteId = entry.Id;
            _pendingDeleteButton = button;
            if (button is not null)
            {
                button.Content = "确认删除";
                button.Foreground = (Brush)Application.Current.Resources["DangerBrush"];
            }
            return;
        }

        ResetPendingDelete();
        _model.PermanentlyDelete(entry.Id);
        UpdateEmpty();
    }

    private void ResetPendingDelete()
    {
        if (_pendingDeleteButton is not null)
        {
            _pendingDeleteButton.Content = "彻底删除";
            _pendingDeleteButton.ClearValue(Control.ForegroundProperty);
        }
        _pendingDeleteId = null;
        _pendingDeleteButton = null;
    }
}
