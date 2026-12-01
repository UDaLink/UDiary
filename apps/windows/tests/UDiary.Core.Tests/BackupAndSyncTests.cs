using UDiary.Core.Backup;
using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Storage;
using UDiary.Core.Sync;

namespace UDiary.Core.Tests;

public sealed class BackupAndSyncTests : IDisposable
{
    private readonly string _directory = Path.Combine(Path.GetTempPath(), "udiary-sync-" + Guid.NewGuid().ToString("N"));
    private readonly List<DiaryStore> _stores = new();

    public BackupAndSyncTests() => Directory.CreateDirectory(_directory);

    private DiaryStore NewStore(string name)
    {
        var store = DiaryStore.Open(Path.Combine(_directory, name + ".sqlite"));
        _stores.Add(store);
        return store;
    }

    private static KdfParameters Params() => new()
    {
        MemoryKiB = 1024,
        Iterations = 1,
        Parallelism = 1,
        Salt = Enumerable.Range(0, 16).Select(i => (byte)(i + 1)).ToArray(),
    };

    [Fact]
    public void BackupRoundTripAndWrongPassphrase()
    {
        var store = NewStore("backup-source");
        var vault = new CryptoVault(store.LibraryId);
        vault.Unlock("correct-pass", Params());
        var notebook = store.Notebooks()[0].Notebook;
        var entry = store.CreateEntry(notebook.Id, "备份里的日记");
        var path = Path.Combine(_directory, "test.udiary");

        var count = new BackupService(store, vault).Export(path);
        Assert.Equal(1, count);
        Assert.True(File.Exists(path));

        var inspection = BackupService.Inspect(path, "correct-pass");
        Assert.Equal(store.LibraryId, inspection.Payload.LibraryId);
        Assert.Contains(inspection.Payload.Entries, item => item.Id == entry.Id);
        Assert.Throws<BackupException>(() => BackupService.Inspect(path, "wrong-pass"));

        var target = NewStore("backup-target");
        var targetVault = new CryptoVault(target.LibraryId);
        targetVault.Unlock("correct-pass", Params());
        var report = new BackupService(target, targetVault).Import(path, "correct-pass", adoptLibraryIdIfEmpty: true);
        Assert.Equal(1, report.EntriesAdded);
        Assert.Equal(store.LibraryId, target.LibraryId);
        Assert.Equal("备份里的日记", target.Entry(entry.Id)!.Body);
    }

    [Fact]
    public async Task TwoStoresSyncThroughInMemoryWebDav()
    {
        var remote = new MemoryWebDav();
        var parameters = Params();

        var first = NewStore("device-a");
        var firstVault = new CryptoVault(first.LibraryId);
        firstVault.Unlock("shared-pass", parameters);
        var firstNotebook = first.Notebooks()[0].Notebook;
        var entry = first.CreateEntry(firstNotebook.Id, "从 A 写下的日记");

        var firstEngine = new SyncEngine(first, remote, firstVault,
            requestInterval: TimeSpan.Zero);
        var firstOutcome = await firstEngine.SyncAsync();
        Assert.Equal(1, firstOutcome.Uploaded);
        Assert.True(firstOutcome.RemoteWasEmpty);

        var second = NewStore("device-b");
        var secondVault = new CryptoVault(second.LibraryId);
        var secondEngine = new SyncEngine(second, remote, secondVault,
            requestInterval: TimeSpan.Zero);
        var remoteKdf = await secondEngine.RemoteKdfParametersAsync();
        Assert.NotNull(remoteKdf);
        secondVault.Unlock("shared-pass", remoteKdf!);
        var secondOutcome = await secondEngine.SyncAsync();

        Assert.Equal(1, secondOutcome.Downloaded);
        Assert.Equal(first.LibraryId, second.LibraryId);
        var downloaded = second.Entry(entry.Id);
        Assert.NotNull(downloaded);
        Assert.Equal("从 A 写下的日记", downloaded!.Body);
        Assert.Equal(firstNotebook.Id, downloaded.NotebookId);
    }

    public void Dispose()
    {
        foreach (var store in _stores) store.Dispose();
        try { Directory.Delete(_directory, recursive: true); } catch { }
    }
}

internal sealed class MemoryWebDav : IWebDavClient
{
    private sealed record FileValue(byte[] Data, string ETag, DateTimeOffset Date);
    private readonly Dictionary<string, FileValue> _files = new(StringComparer.Ordinal);
    private int _etag;

    public Task EnsureDirectoryAsync(string path, CancellationToken cancellationToken = default) =>
        Task.CompletedTask;

    public Task<WebDavResponse?> GetAsync(string path, CancellationToken cancellationToken = default)
    {
        path = Normalize(path);
        if (!_files.TryGetValue(path, out var value)) return Task.FromResult<WebDavResponse?>(null);
        return Task.FromResult<WebDavResponse?>(new WebDavResponse
        {
            Data = value.Data,
            ETag = value.ETag,
            ServerDate = value.Date,
            StatusCode = 200,
        });
    }

    public Task<string?> PutAsync(byte[] data, string path, string? ifMatch,
        CancellationToken cancellationToken = default)
    {
        path = Normalize(path);
        _files.TryGetValue(path, out var existing);
        if (ifMatch is not null && existing?.ETag != ifMatch)
        {
            throw new WebDavException("precondition", 412);
        }
        var etag = $"\"etag-{++_etag}\"";
        _files[path] = new FileValue(data, etag, DateTimeOffset.UtcNow);
        return Task.FromResult<string?>(etag);
    }

    public Task DeleteAsync(string path, CancellationToken cancellationToken = default)
    {
        _files.Remove(Normalize(path));
        return Task.CompletedTask;
    }

    public Task TestConnectionAsync(CancellationToken cancellationToken = default) => Task.CompletedTask;

    private static string Normalize(string path) => path.Trim('/');
}
