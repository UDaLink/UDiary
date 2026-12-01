using System.Collections.ObjectModel;
using System.Text;
using UDiary.Core.Backup;
using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Json;
using UDiary.Core.Storage;
using UDiary.Core.Sync;
using Microsoft.UI.Xaml;
using Windows.Security.Credentials.UI;

namespace UDiary.Windows;

public enum LaunchPhase
{
    Setup,
    Locked,
    Ready,
}

public enum SidebarKind
{
    All,
    Notebook,
    Tag,
}

public sealed class EntryListItem
{
    public required DiaryEntry Entry { get; init; }
    public required string DateText { get; init; }
    public required string Excerpt { get; init; }
    public required string NotebookName { get; init; }
    public required string TagsText { get; init; }
    public bool HasTags => TagsText.Length > 0;
    public bool HasNotebook => NotebookName.Length > 0;
    public bool IsBlank => string.IsNullOrWhiteSpace(Entry.Body);
    public Visibility TagsVisibility => HasTags ? Visibility.Visible : Visibility.Collapsed;
    public Visibility NotebookVisibility => HasNotebook ? Visibility.Visible : Visibility.Collapsed;
}

public sealed class AppModel : ObservableObject, IDisposable
{
    private LaunchPhase _launchState;
    private KdfParameters? _kdfParameters;
    private bool _isAppLocked;
    private bool _isSyncing;
    private string _syncStatus = "";
    private bool _syncFailed;
    private string? _lastError;
    private string _searchText = "";
    private SidebarKind _sidebarKind = SidebarKind.All;
    private NotebookId? _selectedNotebookId;
    private TagId? _selectedTagId;
    private EntryListItem? _selectedEntry;
    private string _selectionTitle = "所有日记";
    private DateTimeOffset _lastActivity = DateTimeOffset.Now;
    private bool? _helloAvailable;

    public AppModel()
    {
        Store = DiaryStore.Open(DiaryStore.DefaultDatabasePath());
        Store.PurgeTrash(30);
        Vault = new CryptoVault(Store.LibraryId);
        Settings = new SettingsStore();

        var raw = Store.LibraryMeta("kdf_parameters");
        if (!string.IsNullOrWhiteSpace(raw))
        {
            try
            {
                _kdfParameters = UDiaryJson.Deserialize<KdfParameters>(raw);
                _launchState = LaunchPhase.Locked;
            }
            catch
            {
                _launchState = LaunchPhase.Setup;
            }
        }
        else
        {
            _launchState = LaunchPhase.Setup;
        }
    }

    public DiaryStore Store { get; }
    public CryptoVault Vault { get; private set; }
    public SettingsStore Settings { get; }
    public string DatabasePath => DiaryStore.DefaultDatabasePath();

    public ObservableCollection<NotebookSummary> Notebooks { get; } = new();
    public ObservableCollection<Tag> Tags { get; } = new();
    public ObservableCollection<EntryListItem> Entries { get; } = new();
    public ObservableCollection<DiaryEntry> TrashEntries { get; } = new();
    public ObservableCollection<ConflictRecord> OpenConflicts { get; } = new();

    public LaunchPhase LaunchState
    {
        get => _launchState;
        private set
        {
            if (SetProperty(ref _launchState, value))
            {
                OnPropertyChanged(nameof(IsReady));
            }
        }
    }

    public bool IsReady => LaunchState == LaunchPhase.Ready;

    public bool IsAppLocked
    {
        get => _isAppLocked;
        private set => SetProperty(ref _isAppLocked, value);
    }

    public bool IsSyncing
    {
        get => _isSyncing;
        private set => SetProperty(ref _isSyncing, value);
    }

    public string SyncStatus
    {
        get => _syncStatus;
        private set => SetProperty(ref _syncStatus, value);
    }

    public bool SyncFailed
    {
        get => _syncFailed;
        private set => SetProperty(ref _syncFailed, value);
    }

    public string? LastError
    {
        get => _lastError;
        private set => SetProperty(ref _lastError, value);
    }

    public string SearchText
    {
        get => _searchText;
        set
        {
            if (!SetProperty(ref _searchText, value ?? "")) return;
            OnPropertyChanged(nameof(IsSearchActive));
            RefreshEntries(selectFirst: true);
        }
    }

    public bool IsSearchActive => !string.IsNullOrWhiteSpace(SearchText);

    public SidebarKind SidebarKind
    {
        get => _sidebarKind;
        private set => SetProperty(ref _sidebarKind, value);
    }

    public NotebookId? SelectedNotebookId
    {
        get => _selectedNotebookId;
        private set => SetProperty(ref _selectedNotebookId, value);
    }

    public TagId? SelectedTagId
    {
        get => _selectedTagId;
        private set => SetProperty(ref _selectedTagId, value);
    }

    public string SelectionTitle
    {
        get => _selectionTitle;
        private set => SetProperty(ref _selectionTitle, value);
    }

    public EntryListItem? SelectedEntry
    {
        get => _selectedEntry;
        set => SetProperty(ref _selectedEntry, value);
    }

    public NotebookSummary? CurrentNotebook =>
        Notebooks.FirstOrDefault(summary => summary.Notebook.Id == Store.CurrentNotebookId());

    public bool CanCreateEntry => LaunchState == LaunchPhase.Ready && Notebooks.Count > 0;

    public string BackupFileName()
    {
        return $"UDiary-{DateTime.Now:yyyyMMdd-HHmm}.udiary";
    }

    // MARK: - Setup and unlock

    public void CompleteSetup(string passphrase)
    {
        var parameters = KdfParameters.Random();
        Vault.Unlock(passphrase, parameters);
        PersistKdf(parameters);
        SavePassphraseCheck();
        Store.Bootstrap("我的日记");
        LaunchState = LaunchPhase.Ready;
        Reload(initial: true);
    }

    public void Unlock(string passphrase)
    {
        if (_kdfParameters is null) throw new CryptoException("The library has no passphrase.");
        Vault.Unlock(passphrase, _kdfParameters);
        VerifyPassphraseOrThrow();
        LaunchState = LaunchPhase.Ready;
        Reload(initial: true);
        _ = AutoSyncIfNeededAsync(force: true);
    }

    public void UnlockForAppLock(string passphrase)
    {
        if (_kdfParameters is null) throw new CryptoException("The library has no passphrase.");
        Vault.Unlock(passphrase, _kdfParameters);
        VerifyPassphraseOrThrow();
        IsAppLocked = false;
        NoteActivity();
    }

    public void LockVault()
    {
        Vault.Lock();
        LaunchState = LaunchPhase.Locked;
        IsAppLocked = false;
        SelectedEntry = null;
    }

    public void LockUI()
    {
        if (LaunchState != LaunchPhase.Ready || !Settings.AppLockEnabled || !Vault.IsUnlocked) return;
        IsAppLocked = true;
    }

    public async Task<bool> IsHelloAvailableAsync()
    {
        if (_helloAvailable is not null) return _helloAvailable.Value;
        try
        {
            var availability = await UserConsentVerifier.CheckAvailabilityAsync();
            _helloAvailable = availability == UserConsentVerifierAvailability.Available;
        }
        catch
        {
            _helloAvailable = false;
        }
        return _helloAvailable.Value;
    }

    public async Task<bool> UnlockUIWithHelloAsync()
    {
        if (!Settings.HelloEnabled) throw new InvalidOperationException("Windows Hello 未启用。");
        var result = await UserConsentVerifier.RequestVerificationAsync("解锁予记");
        if (result != UserConsentVerificationResult.Verified)
        {
            throw new InvalidOperationException("Windows Hello 未通过验证。");
        }
        IsAppLocked = false;
        NoteActivity();
        return true;
    }

    public void NoteActivity() => _lastActivity = DateTimeOffset.Now;

    public void CheckAutoLock()
    {
        if (LaunchState != LaunchPhase.Ready || !Settings.AppLockEnabled ||
            Settings.AutoLockMinutes <= 0 || IsAppLocked || !Vault.IsUnlocked) return;
        if (DateTimeOffset.Now - _lastActivity >= TimeSpan.FromMinutes(Settings.AutoLockMinutes))
        {
            LockUI();
        }
    }

    private void PersistKdf(KdfParameters parameters)
    {
        var json = Encoding.UTF8.GetString(UDiaryJson.SerializeToUtf8Bytes(parameters));
        Store.SetLibraryMeta("kdf_parameters", json);
        _kdfParameters = parameters;
    }

    private const string PassphraseCheckKey = "passphrase_check";

    private void SavePassphraseCheck()
    {
        var envelope = Vault.MakePassphraseCheck();
        Store.SetLibraryMeta(PassphraseCheckKey, Convert.ToBase64String(envelope));
    }

    private void VerifyPassphraseOrThrow()
    {
        var raw = Store.LibraryMeta(PassphraseCheckKey);
        if (string.IsNullOrWhiteSpace(raw)) return;
        var envelope = Convert.FromBase64String(raw);
        if (!Vault.VerifyPassphraseCheck(envelope))
        {
            Vault.Lock();
            throw new CryptoException("密码不对。");
        }
    }

    // MARK: - Reloading

    public void Reload(bool initial = false)
    {
        if (LaunchState != LaunchPhase.Ready) return;

        var notebooks = Store.Notebooks();
        Notebooks.Clear();
        foreach (var notebook in notebooks) Notebooks.Add(notebook);

        Tags.Clear();
        foreach (var tag in Store.Tags()) Tags.Add(tag);

        OpenConflicts.Clear();
        foreach (var conflict in Store.OpenConflicts()) OpenConflicts.Add(conflict);

        OnPropertyChanged(nameof(CurrentNotebook));
        OnPropertyChanged(nameof(CanCreateEntry));

        if (initial || !IsSelectionValid)
        {
            var current = Store.CurrentNotebookId();
            if (notebooks.Any(item => item.Notebook.Id == current))
            {
                SelectNotebook(current!.Value, refresh: false);
            }
            else
            {
                SelectAll(refresh: false);
            }
        }

        RefreshEntries(selectFirst: initial || SelectedEntry is null);
    }

    private bool IsSelectionValid => SidebarKind switch
    {
        SidebarKind.All => true,
        SidebarKind.Notebook => Notebooks.Any(item => item.Notebook.Id == SelectedNotebookId),
        SidebarKind.Tag => Tags.Any(item => item.Id == SelectedTagId),
        _ => false,
    };

    public void SelectAll(bool refresh = true)
    {
        SidebarKind = SidebarKind.All;
        SelectedNotebookId = null;
        SelectedTagId = null;
        SelectionTitle = "所有日记";
        SearchText = "";
        if (refresh) RefreshEntries(selectFirst: true);
    }

    public void SelectNotebook(NotebookId id, bool refresh = true)
    {
        SidebarKind = SidebarKind.Notebook;
        SelectedNotebookId = id;
        SelectedTagId = null;
        SelectionTitle =
            Notebooks.FirstOrDefault(item => item.Notebook.Id == id)?.Notebook.Name ?? "我的日记";
        Store.SetCurrentNotebook(id);
        SearchText = "";
        if (refresh) RefreshEntries(selectFirst: true);
    }

    public void SelectTag(TagId id, bool refresh = true)
    {
        SidebarKind = SidebarKind.Tag;
        SelectedTagId = id;
        SelectedNotebookId = null;
        SelectionTitle = "#" + (Tags.FirstOrDefault(item => item.Id == id)?.Name ?? "");
        SearchText = "";
        if (refresh) RefreshEntries(selectFirst: true);
    }

    public void RefreshEntries(bool selectFirst = false)
    {
        if (LaunchState != LaunchPhase.Ready) return;

        List<DiaryEntry> entries;
        if (IsSearchActive)
        {
            entries = Store.Search(SearchText.Trim());
        }
        else
        {
            entries = SidebarKind switch
            {
                SidebarKind.All => Store.AllEntries(),
                SidebarKind.Notebook when SelectedNotebookId is { } id => Store.Entries(id),
                SidebarKind.Tag when SelectedTagId is { } id => Store.EntriesTagged(id),
                _ => Store.AllEntries(),
            };
        }

        var selectedId = SelectedEntry?.Entry.Id;
        Entries.Clear();
        foreach (var entry in entries) Entries.Add(ToListItem(entry));

        if (selectFirst || selectedId is null ||
            !Entries.Any(item => item.Entry.Id == selectedId))
        {
            SelectedEntry = Entries.FirstOrDefault();
        }
        else
        {
            SelectedEntry = Entries.FirstOrDefault(item => item.Entry.Id == selectedId) ?? Entries.FirstOrDefault();
        }
    }

    private EntryListItem ToListItem(DiaryEntry entry)
    {
        var notebook = Notebooks.FirstOrDefault(item => item.Notebook.Id == entry.NotebookId)?.Notebook.Name ?? "";
        var tagNames = entry.TagIds
            .Select(id => Tags.FirstOrDefault(tag => tag.Id == id)?.Name)
            .Where(name => !string.IsNullOrWhiteSpace(name))
            .Select(name => "#" + name)
            .ToList();
        return new EntryListItem
        {
            Entry = entry,
            DateText = entry.DatedAt.LocalDateTime.ToString("M月d日 HH:mm"),
            Excerpt = string.IsNullOrWhiteSpace(entry.Body) ? "空白日记" : EntryFormatting.Excerpt(entry.Body, 160),
            NotebookName = notebook,
            TagsText = string.Join("  ", tagNames),
        };
    }

    // MARK: - Notebooks and tags

    public Notebook? CreateNotebook(string name)
    {
        var trimmed = (name ?? "").Trim();
        if (trimmed.Length == 0) return null;
        var notebook = Store.CreateNotebook(trimmed);
        Reload();
        SelectNotebook(notebook.Id);
        return notebook;
    }

    public void RenameNotebook(NotebookId id, string name)
    {
        var trimmed = (name ?? "").Trim();
        if (trimmed.Length == 0) return;
        Store.RenameNotebook(id, trimmed);
        Reload();
    }

    public void DeleteNotebook(NotebookId id)
    {
        Store.DeleteNotebook(id);
        Reload();
    }

    public Tag? EnsureTag(string name)
    {
        var tag = Store.EnsureTag(name);
        var refreshed = Store.Tags();
        Tags.Clear();
        foreach (var item in refreshed) Tags.Add(item);
        return tag;
    }

    public void RenameTag(TagId id, string name)
    {
        var trimmed = (name ?? "").Trim();
        if (trimmed.Length == 0) return;
        Store.RenameTag(id, trimmed);
        Reload();
    }

    public void DeleteTag(TagId id)
    {
        Store.DeleteTag(id);
        Reload();
    }

    // MARK: - Entries

    public DiaryEntry? CreateEntry()
    {
        if (LaunchState != LaunchPhase.Ready) return null;
        if (Notebooks.Count == 0)
        {
            Store.Bootstrap("我的日记");
            Reload();
        }

        var notebookId = SelectedNotebookId ?? CurrentNotebook?.Notebook.Id ?? Notebooks.FirstOrDefault()?.Notebook.Id;
        if (notebookId is null) return null;
        var entry = Store.CreateEntry(notebookId.Value);
        SelectNotebook(notebookId.Value, refresh: false);
        RefreshEntries();
        Reload();
        SelectedEntry = Entries.FirstOrDefault(item => item.Entry.Id == entry.Id);
        return entry;
    }

    public DiaryEntry? SaveEntry(EntryId id, string body, NotebookId notebookId, DateTimeOffset datedAt,
        IEnumerable<TagId> tagIds)
    {
        var updated = Store.UpdateEntry(id, body, notebookId, datedAt, tagIds);
        var selectedId = SelectedEntry?.Entry.Id ?? id;
        RefreshEntries();
        SelectedEntry = Entries.FirstOrDefault(item => item.Entry.Id == selectedId) ?? SelectedEntry;
        var notebooks = Store.Notebooks();
        Notebooks.Clear();
        foreach (var item in notebooks) Notebooks.Add(item);
        return updated;
    }

    public string? Draft(EntryId id) => Store.Draft(id);
    public void SaveDraft(EntryId id, string body) => Store.SaveDraft(id, body);
    public void ClearDraft(EntryId id) => Store.ClearDraft(id);

    public void DiscardEmptyEntry(EntryId id)
    {
        var entry = Store.Entry(id);
        if (entry is null || !string.IsNullOrWhiteSpace(entry.Body)) return;
        Store.HardDeleteEntry(id);
        Store.ClearDraft(id);
        RefreshEntries(selectFirst: true);
    }

    public void DeleteEntry(EntryId id)
    {
        Store.DeleteEntry(id);
        Store.ClearDraft(id);
        RefreshEntries(selectFirst: true);
    }

    public void LoadTrash()
    {
        TrashEntries.Clear();
        foreach (var entry in Store.DeletedEntries()) TrashEntries.Add(entry);
    }

    public void RestoreFromTrash(EntryId id)
    {
        Store.RestoreEntry(id);
        LoadTrash();
        Reload();
    }

    public void PermanentlyDelete(EntryId id)
    {
        Store.HardDeleteEntry(id);
        LoadTrash();
        Reload();
    }

    public void ResolveConflict(ConflictRecord conflict, ConflictSide side)
    {
        Store.ResolveConflict(conflict.Id, side);
        Reload();
    }

    // MARK: - Sync

    public async Task SyncNowAsync()
    {
        if (LaunchState != LaunchPhase.Ready || !Vault.IsUnlocked || IsSyncing) return;
        var configuration = Settings.Configuration;
        if (configuration is null)
        {
            SyncFailed = true;
            SyncStatus = "尚未配置 WebDAV";
            return;
        }

        IsSyncing = true;
        SyncFailed = false;
        SyncStatus = "准备同步…";
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(75));
        using var client = new HttpWebDavClient(configuration);
        var engine = new SyncEngine(Store, client, Vault, configuration.RootPath, progress: progress =>
        {
            App.Dispatcher.TryEnqueue(() =>
            {
                SyncStatus = progress.Phase switch
                {
                    SyncPhase.Preparing => "准备同步…",
                    SyncPhase.Downloading => $"正在下载 {progress.Completed}/{progress.Total}",
                    SyncPhase.Uploading => $"正在上传 {progress.Completed}/{progress.Total}",
                    SyncPhase.Indexing => "正在写入索引…",
                    SyncPhase.Finished => progress.Message ?? "同步完成",
                    _ => "同步中…",
                };
            });
        });

        try
        {
            var outcome = await engine.SyncAsync(timeout.Token);
            Settings.LastSyncAt = DateTimeOffset.Now;
            SyncStatus = outcome.Summary;
            Reload();
        }
        catch (OperationCanceledException)
        {
            SyncFailed = true;
            SyncStatus = "同步超时，请检查网络或 WebDAV 设置。";
        }
        catch (Exception error)
        {
            SyncFailed = true;
            SyncStatus = ErrorText(error);
        }
        finally
        {
            IsSyncing = false;
        }
    }

    public async Task AutoSyncIfNeededAsync(bool force)
    {
        if (LaunchState != LaunchPhase.Ready || !Vault.IsUnlocked || !Settings.IsSyncConfigured || IsSyncing) return;
        if (!force && Settings.LastSyncAt is { } last &&
            DateTimeOffset.Now - last < TimeSpan.FromMinutes(1)) return;
        await SyncNowAsync();
    }

    public async Task TestConnectionAsync()
    {
        var configuration = Settings.Configuration ??
                            throw new WebDavException("尚未配置 WebDAV");
        using var client = new HttpWebDavClient(configuration);
        await client.TestConnectionAsync();
    }

    // MARK: - Restore

    public ImportReport RestoreBackupForSetup(string path, string passphrase, Action? beforeActivate = null)
    {
        var inspection = BackupService.Inspect(path, passphrase);
        Store.AdoptLibraryId(inspection.Payload.LibraryId);

        var vault = new CryptoVault(Store.LibraryId);
        vault.Unlock(passphrase, inspection.Manifest.Kdf);
        var report = Store.MergeImported(
            inspection.Payload.Notebooks,
            inspection.Payload.Tags,
            inspection.Payload.Entries);
        Vault = vault;
        PersistKdf(inspection.Manifest.Kdf);
        SavePassphraseCheck();
        beforeActivate?.Invoke();
        LaunchState = LaunchPhase.Ready;
        Reload(initial: true);
        return report;
    }

    public async Task<SyncOutcome> RestoreFromCloudAsync(WebDavConfiguration configuration, string passphrase, Action? beforeActivate = null)
    {
        using var client = new HttpWebDavClient(configuration);
        var engine = new SyncEngine(Store, client, Vault, configuration.RootPath);
        var remoteParameters = await engine.RemoteKdfParametersAsync();
        if (remoteParameters is null)
        {
            throw new InvalidOperationException("这个 WebDAV 目录里还没有予记的云端库。");
        }
        Vault.Unlock(passphrase, remoteParameters);
        var outcome = await engine.SyncAsync();
        PersistKdf(remoteParameters);
        SavePassphraseCheck();

        Settings.ServerUrl = configuration.BaseUrl.ToString();
        Settings.Username = configuration.Username;
        Settings.Password = configuration.Password;
        Settings.RootPath = configuration.RootPath;
        Settings.LastSyncAt = DateTimeOffset.Now;
        beforeActivate?.Invoke();
        LaunchState = LaunchPhase.Ready;
        Reload(initial: true);
        return outcome;
    }

    // MARK: - Backup

    public int ExportBackup(string path) =>
        new BackupService(Store, Vault).Export(path);

    public ImportReport ImportBackup(string path, string passphrase)
    {
        var report = new BackupService(Store, Vault).Import(path, passphrase);
        Reload();
        return report;
    }

    // MARK: - Helpers

    public string ErrorText(Exception error)
    {
        if (error is WebDavException webdav)
        {
            if (webdav.IsUnauthorized) return "账号或应用密码不正确，请检查后重试。";
            if (webdav.IsRateLimited) return "同步请求太频繁，请稍后再试。";
            if (webdav.StatusCode is { } status) return $"服务器返回错误（HTTP {status}）。";
            return "服务器响应无法识别，请检查 WebDAV 地址和目录。";
        }
        if (error is BackupException)
        {
            return "无法读取备份：密码不对，或文件已损坏。";
        }
        if (error is CryptoException)
        {
            return "密码不对，再试一次。";
        }
        return string.IsNullOrWhiteSpace(error.Message) ? "操作失败，请稍后再试。" : error.Message;
    }

    public void SetError(string? message) => LastError = message;

    public void Dispose()
    {
        Vault.Lock();
        Store.Dispose();
    }
}
