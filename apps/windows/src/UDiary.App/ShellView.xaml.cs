using System.Collections.Specialized;
using System.ComponentModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using UDiary.Core.Domain;
using UDiary.Core.Storage;
using Windows.System;

namespace UDiary.Windows;

public sealed partial class ShellView : UserControl
{
    private readonly AppModel _model;
    private readonly EditorView _editor;
    private readonly DispatcherTimer _lockTimer;
    private bool _syncingSelection;
    private bool _focusMode;
    private bool _helloPrompted;
    private bool _locking;

    public ShellView(AppModel model)
    {
        InitializeComponent();
        _model = model;
        _editor = new EditorView(model);
        EditorHost.Content = _editor;

        NotebookList.ItemsSource = _model.Notebooks;
        TagList.ItemsSource = _model.Tags;
        EntryList.ItemsSource = _model.Entries;

        _model.PropertyChanged += ModelOnPropertyChanged;
        _model.Notebooks.CollectionChanged += NotebooksOnCollectionChanged;
        _model.Tags.CollectionChanged += TagsOnCollectionChanged;
        _model.Entries.CollectionChanged += EntriesOnCollectionChanged;
        _model.OpenConflicts.CollectionChanged += ConflictsOnCollectionChanged;

        _lockTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(8) };
        _lockTimer.Tick += (_, _) => _model.CheckAutoLock();
        _lockTimer.Start();

        AddHandler(KeyDownEvent, new KeyEventHandler((_, _) => _model.NoteActivity()), true);
        Loaded += (_, _) =>
        {
            SyncSelectionFromModel();
            UpdateCounts();
            UpdateSyncStatus();
            UpdateLockOverlay();
            _editor.LoadEntry(_model.SelectedEntry?.Entry);
            if (App.MainWindowInstance is { } window)
            {
                window.Activated += Window_Activated;
            }
        };
        Unloaded += (_, _) =>
        {
            _lockTimer.Stop();
            _editor.FlushPendingSave();
            if (App.MainWindowInstance is { } window)
            {
                window.Activated -= Window_Activated;
            }
        };
    }

    private void ModelOnPropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        switch (e.PropertyName)
        {
            case nameof(AppModel.SelectedEntry):
                _syncingSelection = true;
                EntryList.SelectedItem = _model.SelectedEntry;
                _syncingSelection = false;
                _editor.LoadEntry(_model.SelectedEntry?.Entry);
                break;
            case nameof(AppModel.SearchText):
                if (SearchBox.Text != _model.SearchText) SearchBox.Text = _model.SearchText;
                ClearSearchButton.Visibility = _model.IsSearchActive ? Visibility.Visible : Visibility.Collapsed;
                ListTitle.Text = _model.IsSearchActive ? "搜索" : _model.SelectionTitle;
                UpdateCounts();
                break;
            case nameof(AppModel.SelectionTitle):
                ListTitle.Text = _model.IsSearchActive ? "搜索" : _model.SelectionTitle;
                break;
            case nameof(AppModel.IsSyncing):
                SyncProgress.IsActive = _model.IsSyncing;
                SyncProgress.Visibility = _model.IsSyncing ? Visibility.Visible : Visibility.Collapsed;
                SyncIcon.Visibility = _model.IsSyncing ? Visibility.Collapsed : Visibility.Visible;
                break;
            case nameof(AppModel.SyncStatus):
                UpdateSyncStatus();
                break;
            case nameof(AppModel.SyncFailed):
                UpdateSyncStatus();
                break;
            case nameof(AppModel.IsAppLocked):
                UpdateLockOverlay();
                break;
            case nameof(AppModel.LaunchState):
                if (_model.LaunchState != LaunchPhase.Ready) _editor.FlushPendingSave();
                break;
        }
    }

    private void NotebooksOnCollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        SyncSelectionFromModel();
        UpdateCounts();
    }

    private void TagsOnCollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        SyncSelectionFromModel();
        UpdateCounts();
    }

    private void EntriesOnCollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        UpdateCounts();
        UpdateEmptyState();
    }

    private void ConflictsOnCollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        UpdateConflictBadge();
    }

    private void SyncSelectionFromModel()
    {
        _syncingSelection = true;
        try
        {
            if (_model.SidebarKind == SidebarKind.Notebook && _model.SelectedNotebookId is { } notebookId)
            {
                NotebookList.SelectedItem = _model.Notebooks.FirstOrDefault(
                    item => item.Notebook.Id == notebookId);
                TagList.SelectedItem = null;
            }
            else if (_model.SidebarKind == SidebarKind.Tag && _model.SelectedTagId is { } tagId)
            {
                TagList.SelectedItem = _model.Tags.FirstOrDefault(item => item.Id == tagId);
                NotebookList.SelectedItem = null;
            }
            else
            {
                NotebookList.SelectedItem = null;
                TagList.SelectedItem = null;
            }

            AllEntriesButton.Background = _model.SidebarKind == SidebarKind.All
                ? (Brush)Application.Current.Resources["AccentSoftBrush"]
                : new SolidColorBrush(Microsoft.UI.Colors.Transparent);

            EntryList.SelectedItem = _model.SelectedEntry;
            ListTitle.Text = _model.IsSearchActive ? "搜索" : _model.SelectionTitle;
            if (SearchBox.Text != _model.SearchText) SearchBox.Text = _model.SearchText;
            ClearSearchButton.Visibility = _model.IsSearchActive ? Visibility.Visible : Visibility.Collapsed;
        }
        finally
        {
            _syncingSelection = false;
        }
    }

    private void UpdateCounts()
    {
        AllCountText.Text = _model.Store.AllEntries().Count.ToString();
        ListCountText.Text = $"{_model.Entries.Count} 篇";
        UpdateEmptyState();
        UpdateConflictBadge();
    }

    private void UpdateSyncStatus()
    {
        SyncStatusText.Text = string.IsNullOrWhiteSpace(_model.SyncStatus)
            ? (_model.Settings.IsSyncConfigured ? "尚未同步" : "尚未配置同步")
            : _model.SyncStatus;
        SyncDot.Fill = _model.SyncFailed
            ? (Brush)Application.Current.Resources["DangerBrush"]
            : (Brush)Application.Current.Resources["AccentBrush"];
    }

    private void UpdateEmptyState()
    {
        var empty = _model.Entries.Count == 0;
        EmptyListState.Visibility = empty ? Visibility.Visible : Visibility.Collapsed;
        if (!empty) return;
        EmptyListTitle.Text = _model.IsSearchActive ? "没有找到" : "这一本还是空白";
        EmptyListMessage.Text = _model.IsSearchActive ? "换个词试试。" : "写下第一篇。";
    }

    private void UpdateConflictBadge()
    {
        var count = _model.OpenConflicts.Count;
        ConflictButton.Visibility = count > 0 ? Visibility.Visible : Visibility.Collapsed;
        ConflictCountText.Text = count.ToString();
        ConflictMenuItem.Text = count > 0 ? $"同步冲突（{count}）" : "同步冲突";
        ConflictMenuItem.IsEnabled = count > 0;
    }

    private void UpdateLockOverlay()
    {
        var locked = _model.IsAppLocked;
        LockOverlay.Visibility = locked ? Visibility.Visible : Visibility.Collapsed;
        if (!locked)
        {
            LockPasswordBox.Password = "";
            LockErrorText.Visibility = Visibility.Collapsed;
            LockProgress.Visibility = Visibility.Collapsed;
            LockProgress.IsActive = false;
            _helloPrompted = false;
            return;
        }

        _ = ShowLockOptionsAsync();
    }

    private async Task ShowLockOptionsAsync()
    {
        var available = _model.Settings.HelloEnabled && await _model.IsHelloAvailableAsync();
        HelloButton.Visibility = available ? Visibility.Visible : Visibility.Collapsed;
        if (available && !_helloPrompted)
        {
            _helloPrompted = true;
            await TryHelloAsync();
        }
        else if (!available)
        {
            LockPasswordBox.Focus(FocusState.Programmatic);
        }
    }

    private void Window_Activated(object sender, WindowActivatedEventArgs args)
    {
        if (args.WindowActivationState == WindowActivationState.Deactivated)
        {
            _model.CheckAutoLock();
            return;
        }
        _model.NoteActivity();
        if (_model.IsReady) _ = _model.AutoSyncIfNeededAsync(force: false);
    }

    private void ShellRoot_PointerMoved(object sender, PointerRoutedEventArgs e) => _model.NoteActivity();

    private void AllEntriesButton_Click(object sender, RoutedEventArgs e)
    {
        _editor.FlushPendingSave();
        _model.SelectAll();
        SyncSelectionFromModel();
    }

    private void NotebookList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingSelection) return;
        if (NotebookList.SelectedItem is not NotebookSummary summary) return;
        _editor.FlushPendingSave();
        _model.SelectNotebook(summary.Notebook.Id);
        TagList.SelectedItem = null;
        SyncSelectionFromModel();
    }

    private void TagList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingSelection) return;
        if (TagList.SelectedItem is not Tag tag) return;
        _editor.FlushPendingSave();
        _model.SelectTag(tag.Id);
        NotebookList.SelectedItem = null;
        SyncSelectionFromModel();
    }

    private void EntryList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingSelection) return;
        _editor.FlushPendingSave();
        _model.SelectedEntry = EntryList.SelectedItem as EntryListItem;
    }

    private void SearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_syncingSelection) return;
        _model.SearchText = SearchBox.Text;
        ClearSearchButton.Visibility = _model.IsSearchActive ? Visibility.Visible : Visibility.Collapsed;
        ListTitle.Text = _model.IsSearchActive ? "搜索" : _model.SelectionTitle;
    }

    private void ClearSearchButton_Click(object sender, RoutedEventArgs e)
    {
        SearchBox.Text = "";
        _model.SearchText = "";
    }

    private void NewEntryButton_Click(object sender, RoutedEventArgs e)
    {
        _editor.FlushPendingSave();
        _model.CreateEntry();
    }

    private void NewNotebook_Click(object sender, RoutedEventArgs e) => _ = CreateNotebookAsync();

    private async Task CreateNotebookAsync()
    {
        var dialog = new TextInputDialog("新建日记本", "名称") { XamlRoot = XamlRoot };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        var name = dialog.Value.Trim();
        if (name.Length == 0) return;
        _model.CreateNotebook(name);
        SyncSelectionFromModel();
    }

    private async void RenameNotebook_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not NotebookSummary summary) return;
        var dialog = new TextInputDialog("重命名日记本", "名称", summary.Notebook.Name)
        {
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        _model.RenameNotebook(summary.Notebook.Id, dialog.Value);
        SyncSelectionFromModel();
    }

    private async void DeleteNotebook_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not NotebookSummary summary) return;
        var dialog = new ContentDialog
        {
            Title = "删除这个日记本？",
            Content = "本子里的日记会一起移到回收站，30 天内可以恢复。",
            PrimaryButtonText = "删除并移到回收站",
            CloseButtonText = "取消",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        _model.DeleteNotebook(summary.Notebook.Id);
        SyncSelectionFromModel();
    }

    private void NewTag_Click(object sender, RoutedEventArgs e) => _ = CreateTagAsync();

    private async Task CreateTagAsync()
    {
        var dialog = new TextInputDialog("新建标签", "标签名") { XamlRoot = XamlRoot };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        if (dialog.Value.Trim().Length == 0) return;
        _model.EnsureTag(dialog.Value);
        SyncSelectionFromModel();
    }

    private async void RenameTag_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not Tag tag) return;
        var dialog = new TextInputDialog("重命名标签", "标签名", tag.Name) { XamlRoot = XamlRoot };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        _model.RenameTag(tag.Id, dialog.Value);
        SyncSelectionFromModel();
    }

    private async void DeleteTag_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not Tag tag) return;
        var dialog = new ContentDialog
        {
            Title = "删除这个标签？",
            Content = "标签会从所有日记上移除，日记本身不会删除。",
            PrimaryButtonText = "删除标签",
            CloseButtonText = "取消",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        _model.DeleteTag(tag.Id);
        SyncSelectionFromModel();
    }

    private async void DeleteEntry_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not EntryListItem item) return;
        var dialog = new ContentDialog
        {
            Title = "删除这篇日记？",
            Content = "日记会移到「最近删除」，30 天内可以恢复。",
            PrimaryButtonText = "移到回收站",
            CloseButtonText = "取消",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        if (_model.SelectedEntry?.Entry.Id == item.Entry.Id) _editor.FlushPendingSave();
        _model.DeleteEntry(item.Entry.Id);
        SyncSelectionFromModel();
    }

    private async void SyncButton_Click(object sender, RoutedEventArgs e)
    {
        await _model.SyncNowAsync();
        UpdateSyncStatus();
    }

    private void SyncAccelerator_Invoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        args.Handled = true;
        _ = _model.SyncNowAsync();
    }

    private void NewEntryAccelerator_Invoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        args.Handled = true;
        if (_model.CanCreateEntry)
        {
            _editor.FlushPendingSave();
            _model.CreateEntry();
        }
    }

    private void SearchAccelerator_Invoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        args.Handled = true;
        SearchBox.Focus(FocusState.Programmatic);
    }

    private void LockAccelerator_Invoked(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs args)
    {
        args.Handled = true;
        LockNow();
    }

    private void LockNow_Click(object sender, RoutedEventArgs e) => LockNow();

    private void LockNow()
    {
        _editor.FlushPendingSave();
        if (_model.Settings.AppLockEnabled) _model.LockUI();
        else _model.LockVault();
    }

    private void LockPasswordButton_Click(object sender, RoutedEventArgs e) => UnlockWithPassword();

    private void LockPasswordBox_KeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == VirtualKey.Enter) UnlockWithPassword();
    }

    private void UnlockWithPassword()
    {
        if (_locking || string.IsNullOrEmpty(LockPasswordBox.Password)) return;
        _locking = true;
        try
        {
            _model.UnlockForAppLock(LockPasswordBox.Password);
            LockErrorText.Visibility = Visibility.Collapsed;
            LockPasswordBox.Password = "";
        }
        catch (Exception error)
        {
            LockErrorText.Text = _model.ErrorText(error);
            LockErrorText.Visibility = Visibility.Visible;
            LockPasswordBox.Password = "";
            LockPasswordBox.Focus(FocusState.Programmatic);
        }
        finally
        {
            _locking = false;
        }
    }

    private async void HelloButton_Click(object sender, RoutedEventArgs e) => await TryHelloAsync();

    private async Task TryHelloAsync()
    {
        if (_locking) return;
        _locking = true;
        LockProgress.IsActive = true;
        LockProgress.Visibility = Visibility.Visible;
        try
        {
            await _model.UnlockUIWithHelloAsync();
            LockErrorText.Visibility = Visibility.Collapsed;
        }
        catch (Exception error)
        {
            LockErrorText.Text = error.Message.Contains("Hello", StringComparison.OrdinalIgnoreCase)
                ? "Windows Hello 未通过，可以输入日记密码。"
                : _model.ErrorText(error);
            LockErrorText.Visibility = Visibility.Visible;
            LockPasswordBox.Focus(FocusState.Programmatic);
        }
        finally
        {
            _locking = false;
            LockProgress.IsActive = false;
            LockProgress.Visibility = Visibility.Collapsed;
        }
    }

    private void Settings_Click(object sender, RoutedEventArgs e) => _ = ShowSettingsAsync();

    private async Task ShowSettingsAsync()
    {
        _editor.FlushPendingSave();
        var dialog = new SettingsDialog(_model) { XamlRoot = XamlRoot };
        await dialog.ShowAsync();
        SyncSelectionFromModel();
    }

    private void Trash_Click(object sender, RoutedEventArgs e) => _ = ShowTrashAsync();

    private async Task ShowTrashAsync()
    {
        _editor.FlushPendingSave();
        var dialog = new TrashDialog(_model) { XamlRoot = XamlRoot };
        await dialog.ShowAsync();
        SyncSelectionFromModel();
    }

    private void ConflictButton_Click(object sender, RoutedEventArgs e) => _ = ShowConflictsAsync();

    private async Task ShowConflictsAsync()
    {
        if (_model.OpenConflicts.Count == 0) return;
        var dialog = new ConflictDialog(_model) { XamlRoot = XamlRoot };
        await dialog.ShowAsync();
        SyncSelectionFromModel();
    }

    private void FocusMode_Click(object sender, RoutedEventArgs e)
    {
        _focusMode = !_focusMode;
        SidebarRoot.Visibility = _focusMode ? Visibility.Collapsed : Visibility.Visible;
        EntryListRoot.Visibility = _focusMode ? Visibility.Collapsed : Visibility.Visible;
        SidebarColumn.Width = _focusMode ? new GridLength(0) : new GridLength(236);
        SidebarSeparatorColumn.Width = _focusMode ? new GridLength(0) : new GridLength(1);
        ListColumn.Width = _focusMode ? new GridLength(0) : new GridLength(332);
        ListSeparatorColumn.Width = _focusMode ? new GridLength(0) : new GridLength(1);
        FocusExitButton.Visibility = _focusMode ? Visibility.Visible : Visibility.Collapsed;
    }

    private void FocusExitButton_Click(object sender, RoutedEventArgs e)
    {
        if (_focusMode) FocusMode_Click(sender, e);
    }
}
