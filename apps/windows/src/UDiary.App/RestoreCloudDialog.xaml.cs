using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using UDiary.Core.Sync;

namespace UDiary.Windows;

public sealed partial class RestoreCloudDialog : ContentDialog
{
    private readonly AppModel _model;
    private bool _busy;

    public RestoreCloudDialog(AppModel model)
    {
        InitializeComponent();
        _model = model;
    }

    private async void PrimaryButton_Click(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        args.Cancel = true;
        if (_busy) return;

        if (!Uri.TryCreate(ServerBox.Text.Trim(), UriKind.Absolute, out var uri))
        {
            ShowError("服务器地址格式不对。");
            return;
        }
        if (string.IsNullOrWhiteSpace(AccountBox.Text) || string.IsNullOrEmpty(DavPasswordBox.Password))
        {
            ShowError("请填写服务器、账号和应用密码。");
            return;
        }
        if (string.IsNullOrEmpty(PassphraseBox.Password))
        {
            ShowError("请填写日记密码。");
            return;
        }

        var deferral = args.GetDeferral();
        SetBusy(true);
        try
        {
            var configuration = new WebDavConfiguration
            {
                BaseUrl = uri,
                Username = AccountBox.Text.Trim(),
                Password = DavPasswordBox.Password,
                RootPath = string.IsNullOrWhiteSpace(RootBox.Text) ? "UDiary/v1" : RootBox.Text.Trim(),
            };
            await _model.RestoreFromCloudAsync(configuration, PassphraseBox.Password, Hide);
        }
        catch (Exception error)
        {
            ShowError(_model.ErrorText(error));
        }
        finally
        {
            SetBusy(false);
            deferral.Complete();
        }
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        Progress.IsActive = busy;
        Progress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
    }

    private void ShowError(string message)
    {
        ErrorText.Text = message;
        ErrorText.Visibility = Visibility.Visible;
    }
}
