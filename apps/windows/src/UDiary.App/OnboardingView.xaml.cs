using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace UDiary.Windows;

public sealed partial class OnboardingView : UserControl
{
    private readonly AppModel _model;
    private bool _busy;

    public OnboardingView(AppModel model)
    {
        InitializeComponent();
        _model = model;
        Loaded += (_, _) => PassphraseBox.Focus(FocusState.Programmatic);
    }

    private async void CreateButton_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) return;
        ErrorText.Visibility = Visibility.Collapsed;
        var passphrase = PassphraseBox.Password;
        if (passphrase.Trim().Length < 6)
        {
            ShowError("密码至少 6 位。");
            return;
        }
        if (passphrase != ConfirmationBox.Password)
        {
            ShowError("两次输入的密码不一致。");
            return;
        }

        SetBusy(true);
        try
        {
            _model.CompleteSetup(passphrase);
        }
        catch (Exception error)
        {
            ShowError(_model.ErrorText(error));
        }
        finally
        {
            SetBusy(false);
        }
    }

    private async void RestoreBackup_Click(object sender, RoutedEventArgs e)
    {
        if (!_model.IsReady)
        {
            var dialog = new RestoreBackupDialog(_model) { XamlRoot = XamlRoot };
            await dialog.ShowAsync();
        }
    }

    private async void RestoreCloud_Click(object sender, RoutedEventArgs e)
    {
        if (!_model.IsReady)
        {
            var dialog = new RestoreCloudDialog(_model) { XamlRoot = XamlRoot };
            await dialog.ShowAsync();
        }
    }

    private void ShowError(string message)
    {
        ErrorText.Text = message;
        ErrorText.Visibility = Visibility.Visible;
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        CreateButton.IsEnabled = !busy;
        CreateButtonText.Visibility = busy ? Visibility.Collapsed : Visibility.Visible;
        CreateProgress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        CreateProgress.IsActive = busy;
    }
}
