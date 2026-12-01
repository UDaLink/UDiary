using System.ComponentModel;
using System.Diagnostics;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace UDiary.Windows;

public sealed partial class SettingsDialog : ContentDialog
{
    private readonly AppModel _model;
    private bool _loading = true;
    private bool _helloAvailable;

    public SettingsDialog(AppModel model)
    {
        InitializeComponent();
        _model = model;
        DataPathText.Text = _model.DatabasePath;
        VersionText.Text = AppInfo.Version;
        AboutVersionText.Text = "UDiary " + AppInfo.Version;

        ServerBox.Text = _model.Settings.ServerUrl;
        AccountBox.Text = _model.Settings.Username;
        DavPasswordBox.Password = _model.Settings.Password;
        RootBox.Text = _model.Settings.RootPath;
        AppLockToggle.IsOn = _model.Settings.AppLockEnabled;
        HelloToggle.IsOn = _model.Settings.HelloEnabled;

        foreach (var item in AutoLockCombo.Items.OfType<ComboBoxItem>())
        {
            if (item.Tag?.ToString() == _model.Settings.AutoLockMinutes.ToString())
            {
                AutoLockCombo.SelectedItem = item;
                break;
            }
        }
        if (AutoLockCombo.SelectedItem is null) AutoLockCombo.SelectedIndex = 1;

        _model.PropertyChanged += ModelOnPropertyChanged;
        Closed += (_, _) => _model.PropertyChanged -= ModelOnPropertyChanged;
        UpdateSyncStatus();
        UpdateLastSync();

        _loading = false;
        Loaded += async (_, _) =>
        {
            _helloAvailable = await _model.IsHelloAvailableAsync();
            HelloToggle.IsEnabled = _helloAvailable && _model.Settings.AppLockEnabled;
            HelloNoteText.Text = _helloAvailable
                ? "Windows Hello 已就绪。冷启动仍需要日记密码。"
                : "这台电脑未配置可用的 Windows Hello，只能用日记密码解锁。";
        };
    }

    private void ModelOnPropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(AppModel.SyncStatus) or nameof(AppModel.SyncFailed)) UpdateSyncStatus();
    }

    private void UpdateSyncStatus()
    {
        SyncStatusText.Text = string.IsNullOrWhiteSpace(_model.SyncStatus)
            ? (_model.Settings.IsSyncConfigured ? "尚未同步" : "尚未配置 WebDAV")
            : _model.SyncStatus;
        SyncStatusText.Foreground = _model.SyncFailed
            ? (Brush)Application.Current.Resources["DangerBrush"]
            : (Brush)Application.Current.Resources["MutedInkBrush"];
    }

    private void UpdateLastSync()
    {
        LastSyncText.Text = _model.Settings.LastSyncAt is { } last
            ? "上次同步：" + last.LocalDateTime.ToString("yyyy年M月d日 HH:mm")
            : "还没有同步过";
    }

    private void ServerBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_loading) _model.Settings.ServerUrl = ServerBox.Text.Trim();
    }

    private void AccountBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_loading) _model.Settings.Username = AccountBox.Text.Trim();
    }

    private void DavPasswordBox_PasswordChanged(object sender, RoutedEventArgs e)
    {
        if (!_loading) _model.Settings.Password = DavPasswordBox.Password;
    }

    private void RootBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_loading) _model.Settings.RootPath = RootBox.Text.Trim();
    }

    private async void TestConnection_Click(object sender, RoutedEventArgs e)
    {
        TestButton.IsEnabled = false;
        SyncProgress.IsActive = true;
        SyncProgress.Visibility = Visibility.Visible;
        try
        {
            await _model.TestConnectionAsync();
            SyncStatusText.Text = "连接成功。";
            SyncStatusText.Foreground = (Brush)Application.Current.Resources["AccentBrush"];
        }
        catch (Exception error)
        {
            SyncStatusText.Text = _model.ErrorText(error);
            SyncStatusText.Foreground = (Brush)Application.Current.Resources["DangerBrush"];
        }
        finally
        {
            TestButton.IsEnabled = true;
            SyncProgress.IsActive = false;
            SyncProgress.Visibility = Visibility.Collapsed;
        }
    }

    private async void SyncNow_Click(object sender, RoutedEventArgs e)
    {
        SyncNowButton.IsEnabled = false;
        SyncProgress.IsActive = true;
        SyncProgress.Visibility = Visibility.Visible;
        try
        {
            await _model.SyncNowAsync();
            UpdateSyncStatus();
            UpdateLastSync();
        }
        finally
        {
            SyncNowButton.IsEnabled = true;
            SyncProgress.IsActive = false;
            SyncProgress.Visibility = Visibility.Collapsed;
        }
    }

    private async void ExportBackup_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var file = await FilePickers.PickBackupDestinationAsync(_model.BackupFileName());
            if (file is null) return;
            var count = _model.ExportBackup(file.Path);
            ShowBackupStatus($"已导出 {count} 篇日记。", false);
        }
        catch (Exception error)
        {
            ShowBackupStatus(_model.ErrorText(error), true);
        }
    }

    private async void ImportBackup_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrEmpty(BackupPassphraseBox.Password))
        {
            ShowBackupStatus("请输入备份时的日记密码。", true);
            return;
        }
        try
        {
            var file = await FilePickers.PickBackupAsync();
            if (file is null) return;
            var report = _model.ImportBackup(file.Path, BackupPassphraseBox.Password);
            BackupPassphraseBox.Password = "";
            ShowBackupStatus(
                $"新增日记 {report.EntriesAdded} 篇，更新 {report.EntriesUpdated} 篇，跳过 {report.EntriesSkipped} 篇；" +
                $"新增日记本 {report.NotebooksAdded} 个，合并标签 {report.TagsMerged} 个。",
                false);
        }
        catch (Exception error)
        {
            ShowBackupStatus(_model.ErrorText(error), true);
        }
    }

    private void ShowBackupStatus(string message, bool error)
    {
        BackupStatusText.Text = message;
        BackupStatusText.Foreground = error
            ? (Brush)Application.Current.Resources["DangerBrush"]
            : (Brush)Application.Current.Resources["AccentBrush"];
        BackupStatusText.Visibility = Visibility.Visible;
    }

    private void OpenDataFolder_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var path = _model.DatabasePath;
            if (File.Exists(path))
            {
                Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"")
                {
                    UseShellExecute = true,
                });
            }
            else
            {
                Process.Start(new ProcessStartInfo("explorer.exe", Path.GetDirectoryName(path)!)
                {
                    UseShellExecute = true,
                });
            }
        }
        catch
        {
            // Opening Explorer is best-effort.
        }
    }

    private void AppLockToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_loading) return;
        _model.Settings.AppLockEnabled = AppLockToggle.IsOn;
        AutoLockCombo.IsEnabled = AppLockToggle.IsOn;
        HelloToggle.IsEnabled = _helloAvailable && AppLockToggle.IsOn;
    }

    private void AutoLockCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_loading) return;
        if (AutoLockCombo.SelectedItem is ComboBoxItem item &&
            int.TryParse(item.Tag?.ToString(), out var minutes))
        {
            _model.Settings.AutoLockMinutes = minutes;
        }
    }

    private void HelloToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_loading) return;
        _model.Settings.HelloEnabled = HelloToggle.IsOn;
    }

    private void LockNow_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        DispatcherQueue.TryEnqueue(() =>
        {
            if (_model.Settings.AppLockEnabled) _model.LockUI();
            else _model.LockVault();
        });
    }
}
