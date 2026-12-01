using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using UDiary.Core.Storage;

namespace UDiary.Windows;

public sealed partial class ConflictDialog : ContentDialog
{
    private readonly AppModel _model;

    public ConflictDialog(AppModel model)
    {
        InitializeComponent();
        _model = model;
        ConflictList.ItemsSource = _model.OpenConflicts;
        UpdateEmpty();
    }

    private void UpdateEmpty()
    {
        EmptyText.Visibility = _model.OpenConflicts.Count == 0
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void KeepLocal_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not ConflictRecord conflict) return;
        _model.ResolveConflict(conflict, ConflictSide.Local);
        UpdateEmpty();
    }

    private void KeepRemote_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not ConflictRecord conflict) return;
        _model.ResolveConflict(conflict, ConflictSide.Remote);
        UpdateEmpty();
    }
}
