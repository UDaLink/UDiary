using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace UDiary.Windows;

public sealed partial class RestoreBackupDialog : ContentDialog
{
    private readonly AppModel _model;
    private string? _path;
    private bool _busy;

    public RestoreBackupDialog(AppModel model)
    {
        InitializeComponent();
        _model = model;
    }

    private async void ChooseFile_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var file = await FilePickers.PickBackupAsync();
            if (file is null) return;
            _path = file.Path;
            FileNameText.Text = file.Name;
            ErrorText.Visibility = Visibility.Collapsed;
        }
        catch (Exception error)
        {
            ShowError(error.Message);
        }
    }

    private void PrimaryButton_Click(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        args.Cancel = true;
        if (_busy) return;
        if (_path is null)
        {
            ShowError("请先选择备份文件。");
            return;
        }
        if (string.IsNullOrEmpty(PassphraseBox.Password))
        {
            ShowError("请输入备份时的日记密码。");
            return;
        }

        var deferral = args.GetDeferral();
        try
        {
            _busy = true;
            _model.RestoreBackupForSetup(_path, PassphraseBox.Password, Hide);
        }
        catch (Exception error)
        {
            ShowError(_model.ErrorText(error));
        }
        finally
        {
            _busy = false;
            deferral.Complete();
        }
    }

    private void ShowError(string message)
    {
        ErrorText.Text = message;
        ErrorText.Visibility = Visibility.Visible;
    }
}
