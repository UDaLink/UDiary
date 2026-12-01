using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace UDiary.Windows;

public sealed partial class UnlockView : UserControl
{
    private readonly AppModel _model;
    private bool _busy;

    public UnlockView(AppModel model)
    {
        InitializeComponent();
        _model = model;
        Loaded += (_, _) => PassphraseBox.Focus(FocusState.Programmatic);
    }

    private void PassphraseBox_KeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Enter) Unlock();
    }

    private void UnlockButton_Click(object sender, RoutedEventArgs e) => Unlock();

    private void Unlock()
    {
        if (_busy || string.IsNullOrEmpty(PassphraseBox.Password)) return;
        ErrorText.Visibility = Visibility.Collapsed;
        SetBusy(true);
        try
        {
            _model.Unlock(PassphraseBox.Password);
        }
        catch (Exception error)
        {
            ErrorText.Text = _model.ErrorText(error);
            ErrorText.Visibility = Visibility.Visible;
            PassphraseBox.Password = "";
            PassphraseBox.Focus(FocusState.Programmatic);
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        UnlockButton.IsEnabled = !busy;
        UnlockButtonText.Visibility = busy ? Visibility.Collapsed : Visibility.Visible;
        UnlockProgress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        UnlockProgress.IsActive = busy;
    }
}
