using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Json;
using UDiary.Core.Storage;

namespace UDiary.Core.Sync;

public enum SyncPhase
{
    Preparing,
    Downloading,
    Uploading,
    Indexing,
    Finished,
}

public sealed record SyncProgress(SyncPhase Phase, int Completed = 0, int Total = 0, string? Message = null);

public sealed class SyncOutcome
{
    public int Uploaded { get; set; }
    public int Downloaded { get; set; }
    public int Conflicts { get; set; }
    public bool Partial { get; set; }
    public bool RemoteWasEmpty { get; set; }
    public DateTimeOffset StartedAt { get; set; }
    public DateTimeOffset FinishedAt { get; set; }
    public TimeSpan ServerClockOffset { get; set; }

    public string Summary =>
        $"↑{Uploaded} ↓{Downloaded}" + (Conflicts > 0 ? $" ⚠{Conflicts}" : "") + (Partial ? " (partial)" : "");
}

public sealed class SyncException : Exception
{
    public SyncException(string message) : base(message) { }
    public SyncException(string message, Exception inner) : base(message, inner) { }
}

public sealed class SyncEngine
{
    private readonly DiaryStore _store;
    private readonly IWebDavClient _client;
    private readonly CryptoVault _vault;
    private readonly string _root;
    private readonly int _maxRequestsPerSync;
    private readonly TimeSpan _requestInterval;
    private readonly Action<SyncProgress>? _progress;

    private int _requestsUsed;
    private DateTimeOffset _lastRequestAt = DateTimeOffset.MinValue;

    public SyncEngine(DiaryStore store, IWebDavClient client, CryptoVault vault,
        string root = "UDiary/v1", int maxRequestsPerSync = 300,
        TimeSpan? requestInterval = null, Action<SyncProgress>? progress = null)
    {
        _store = store;
        _client = client;
        _vault = vault;
        _root = root.Trim('/');
        _maxRequestsPerSync = maxRequestsPerSync;
        _requestInterval = requestInterval ?? TimeSpan.FromMilliseconds(120);
        _progress = progress;
    }

    public Task TestConnectionAsync(CancellationToken cancellationToken = default) =>
        _client.TestConnectionAsync(cancellationToken);

    public async Task<KdfParameters?> RemoteKdfParametersAsync(CancellationToken cancellationToken = default)
    {
        var response = await CallAsync(() => _client.GetAsync(_root + "/meta/kdf.json", cancellationToken),
            cancellationToken);
        if (response is null) return null;
        try
        {
            return UDiaryJson.Deserialize<KdfParameters>(response.Data);
        }
        catch
        {
            return null;
        }
    }

    public async Task<SyncOutcome> SyncAsync(CancellationToken cancellationToken = default)
    {
        if (!_vault.IsUnlocked || _vault.Parameters is null)
        {
            throw new SyncException("The encryption key is locked.");
        }

        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                return await RunOnceAsync(_vault.Parameters, cancellationToken);
            }
            catch (WebDavException error) when (error.IsPreconditionFailed)
            {
                if (attempt == 2) throw new SyncException("The remote index kept changing; try again later.", error);
            }
        }
        throw new SyncException("The remote index kept changing; try again later.");
    }

    private async Task<SyncOutcome> RunOnceAsync(KdfParameters parameters, CancellationToken cancellationToken)
    {
        var outcome = new SyncOutcome { StartedAt = DateTimeOffset.UtcNow };
        _requestsUsed = 0;
        Report(new SyncProgress(SyncPhase.Preparing));

        await CallAsync(() => _client.EnsureDirectoryAsync(_root, cancellationToken), cancellationToken);
        await CallAsync(() => _client.EnsureDirectoryAsync(_root + "/meta", cancellationToken), cancellationToken);
        await CallAsync(() => _client.EnsureDirectoryAsync(_root + "/entries", cancellationToken), cancellationToken);

        await LoadOrCreateManifestAsync(cancellationToken);
        var remoteKdf = await RemoteKdfParametersAsync(cancellationToken);
        if (remoteKdf is not null)
        {
            if (!remoteKdf.Salt.SequenceEqual(parameters.Salt))
            {
                throw new SyncException("The cloud library uses a different passphrase.");
            }
        }
        else
        {
            var data = UDiaryJson.SerializeToUtf8Bytes(parameters);
            await CallAsync(() => _client.PutAsync(data, _root + "/meta/kdf.json", null, cancellationToken),
                cancellationToken);
        }

        var indexResponse = await CallAsync(() => _client.GetAsync(_root + "/meta/index.enc", cancellationToken),
            cancellationToken);
        RemoteIndex index;
        string? indexETag;
        if (indexResponse is not null)
        {
            var plaintext = _vault.Open(indexResponse.Data, CryptoContext.Index);
            index = UDiaryJson.Deserialize<RemoteIndex>(plaintext);
            indexETag = indexResponse.ETag;
            if (indexResponse.ServerDate is { } serverDate)
            {
                outcome.ServerClockOffset = serverDate - DateTimeOffset.UtcNow;
            }
            if (index.LibraryId != _store.LibraryId)
            {
                throw new SyncException("This cloud folder belongs to another UDiary library.");
            }
        }
        else
        {
            index = new RemoteIndex
            {
                LibraryId = _store.LibraryId,
                DeviceId = _store.DeviceId,
                NotebooksRev = 0,
                TagsRev = 0,
                Entries = new List<IndexEntry>(),
            };
            indexETag = null;
            outcome.RemoteWasEmpty = true;
        }

        index = await MergeNotebooksAsync(index, cancellationToken);
        index = await MergeTagsAsync(index, cancellationToken);

        var localRecords = _store.AllEntryRecords();
        var localMap = localRecords.ToDictionary(record => record.Entry.Id);
        var remoteMap = index.EntryIndex();
        var indexMap = new Dictionary<EntryId, IndexEntry>(remoteMap);

        var downloads = new List<IndexEntry>();
        var uploads = new List<EntryRecord>();
        var conflicts = new List<(EntryRecord Record, IndexEntry Remote)>();

        foreach (var record in localRecords)
        {
            if (remoteMap.TryGetValue(record.Entry.Id, out var remote))
            {
                if (record.Dirty)
                {
                    if (remote.Rev > record.BaseRev) conflicts.Add((record, remote));
                    else uploads.Add(record);
                }
                else if (remote.Rev > record.BaseRev)
                {
                    downloads.Add(remote);
                }
                else if (remote.Rev < record.BaseRev)
                {
                    uploads.Add(record);
                }
            }
            else
            {
                uploads.Add(record);
            }
        }
        foreach (var pair in remoteMap)
        {
            if (!localMap.ContainsKey(pair.Key) && !pair.Value.Deleted) downloads.Add(pair.Value);
        }

        for (var i = 0; i < downloads.Count; i++)
        {
            if (_requestsUsed >= _maxRequestsPerSync)
            {
                outcome.Partial = true;
                break;
            }
            var remote = downloads[i];
            var payload = await FetchEntryAsync(remote.Id, cancellationToken);
            if (payload is null) continue;
            _store.ApplyRemoteEntry(payload.ToEntry());
            indexMap[payload.Id] = new IndexEntry
            {
                Id = payload.Id,
                Rev = payload.Rev,
                UpdatedAt = payload.UpdatedAt,
                Deleted = payload.DeletedAt is not null,
            };
            outcome.Downloaded++;
            if (i % 10 == 0)
            {
                Report(new SyncProgress(SyncPhase.Downloading, outcome.Downloaded, downloads.Count));
            }
        }

        foreach (var (record, remoteRef) in conflicts)
        {
            if (_requestsUsed >= _maxRequestsPerSync)
            {
                outcome.Partial = true;
                break;
            }
            var remote = await FetchEntryAsync(remoteRef.Id, cancellationToken);
            if (remote is null) continue;

            var winner = Decide(record.Entry, remote.ToEntry(), outcome.ServerClockOffset);
            _store.RecordConflict(EntryWire.From(record.Entry), remote, winner);
            outcome.Conflicts++;

            if (winner == ConflictSide.Remote)
            {
                var entry = remote.ToEntry();
                _store.ApplyRemoteEntry(entry);
                indexMap[remote.Id] = new IndexEntry
                {
                    Id = remote.Id,
                    Rev = remote.Rev,
                    UpdatedAt = remote.UpdatedAt,
                    Deleted = remote.DeletedAt is not null,
                };
            }
            else
            {
                _store.ResolveConflictKeepingLocal(record.Entry.Id, remote.Rev);
                var updated = _store.EntryRecord(record.Entry.Id);
                if (updated is not null) uploads.Add(updated);
            }
        }

        var ensuredShards = new HashSet<string>(StringComparer.Ordinal);
        for (var i = 0; i < uploads.Count; i++)
        {
            if (_requestsUsed >= _maxRequestsPerSync)
            {
                outcome.Partial = true;
                break;
            }
            var record = uploads[i];
            var remoteRev = indexMap.TryGetValue(record.Entry.Id, out var existing) ? existing.Rev : 0;
            var rev = Math.Max(record.Entry.Rev, remoteRev + 1);
            var entry = record.Entry;
            entry.Rev = rev;
            entry.DeviceId = _store.DeviceId;

            var plaintext = UDiaryJson.SerializeToUtf8Bytes(EntryWire.From(entry));
            var sealedBytes = _vault.Seal(plaintext, CryptoContext.ForEntry(entry.Id));
            var shard = entry.Id.Shard;
            if (ensuredShards.Add(shard))
            {
                await CallAsync(() => _client.EnsureDirectoryAsync(_root + "/entries/" + shard, cancellationToken),
                    cancellationToken);
            }
            await CallAsync(() => _client.PutAsync(sealedBytes, EntryPath(entry.Id), null, cancellationToken),
                cancellationToken);
            _store.MarkEntrySyncedIfUnchanged(entry.Id, rev, record.Entry.UpdatedAt);

            indexMap[entry.Id] = new IndexEntry
            {
                Id = entry.Id,
                Rev = rev,
                UpdatedAt = entry.UpdatedAt,
                Deleted = entry.DeletedAt is not null,
            };
            outcome.Uploaded++;
            if (i % 10 == 0)
            {
                Report(new SyncProgress(SyncPhase.Uploading, outcome.Uploaded, uploads.Count));
            }
        }

        Report(new SyncProgress(SyncPhase.Indexing));
        index.Entries = indexMap.Values.OrderBy(item => item.Id.ToString(), StringComparer.Ordinal).ToList();
        index.GeneratedAt = DateTimeOffset.UtcNow;
        index.DeviceId = _store.DeviceId;

        var indexPlaintext = UDiaryJson.SerializeToUtf8Bytes(index);
        var sealedIndex = _vault.Seal(indexPlaintext, CryptoContext.Index);
        await CallAsync(() => _client.PutAsync(sealedIndex, _root + "/meta/index.enc", indexETag, cancellationToken),
            cancellationToken);

        outcome.FinishedAt = DateTimeOffset.UtcNow;
        Report(new SyncProgress(SyncPhase.Finished, Message: outcome.Summary));
        return outcome;
    }

    private async Task<RemoteIndex> MergeNotebooksAsync(RemoteIndex index, CancellationToken cancellationToken)
    {
        var state = _store.NotebookSyncState();
        if (index.NotebooksRev > state.Revision && index.NotebooksRev > 0)
        {
            var response = await CallAsync(() => _client.GetAsync(_root + "/meta/notebooks.enc", cancellationToken),
                cancellationToken);
            if (response is not null)
            {
                var plaintext = _vault.Open(response.Data, CryptoContext.Notebooks);
                var payload = UDiaryJson.Deserialize<NotebooksWire>(plaintext);
                _store.ApplyRemoteNotebooks(payload.Notebooks);
                _store.MarkNotebooksSynced(payload.Rev, false);
                index.NotebooksRev = Math.Max(index.NotebooksRev, payload.Rev);
                state = _store.NotebookSyncState();
            }
        }

        if (_store.HasDirtyNotebooks())
        {
            var rev = Math.Max(index.NotebooksRev, state.Revision) + 1;
            var payload = new NotebooksWire
            {
                Rev = rev,
                DeviceId = _store.DeviceId,
                Notebooks = _store.AllNotebooksForSync().Select(NotebookWire.From).ToList(),
            };
            var sealedBytes = _vault.Seal(UDiaryJson.SerializeToUtf8Bytes(payload), CryptoContext.Notebooks);
            await CallAsync(() => _client.PutAsync(sealedBytes, _root + "/meta/notebooks.enc", null, cancellationToken),
                cancellationToken);
            _store.MarkNotebooksSynced(rev, false);
            index.NotebooksRev = rev;
        }
        return index;
    }

    private async Task<RemoteIndex> MergeTagsAsync(RemoteIndex index, CancellationToken cancellationToken)
    {
        var state = _store.TagSyncState();
        if (index.TagsRev > state.Revision && index.TagsRev > 0)
        {
            var response = await CallAsync(() => _client.GetAsync(_root + "/meta/tags.enc", cancellationToken),
                cancellationToken);
            if (response is not null)
            {
                var plaintext = _vault.Open(response.Data, CryptoContext.Tags);
                var payload = UDiaryJson.Deserialize<TagsWire>(plaintext);
                _store.ApplyRemoteTags(payload.Tags);
                _store.MarkTagsSynced(payload.Rev, false);
                index.TagsRev = Math.Max(index.TagsRev, payload.Rev);
                state = _store.TagSyncState();
            }
        }

        if (_store.HasDirtyTags())
        {
            var rev = Math.Max(index.TagsRev, state.Revision) + 1;
            var payload = new TagsWire
            {
                Rev = rev,
                DeviceId = _store.DeviceId,
                Tags = _store.AllTagsForSync().Select(TagWire.From).ToList(),
            };
            var sealedBytes = _vault.Seal(UDiaryJson.SerializeToUtf8Bytes(payload), CryptoContext.Tags);
            await CallAsync(() => _client.PutAsync(sealedBytes, _root + "/meta/tags.enc", null, cancellationToken),
                cancellationToken);
            _store.MarkTagsSynced(rev, false);
            index.TagsRev = rev;
        }
        return index;
    }

    private async Task<RemoteManifest> LoadOrCreateManifestAsync(CancellationToken cancellationToken)
    {
        var path = _root + "/manifest.json";
        var response = await CallAsync(() => _client.GetAsync(path, cancellationToken), cancellationToken);
        if (response is not null)
        {
            RemoteManifest manifest;
            try
            {
                manifest = UDiaryJson.Deserialize<RemoteManifest>(response.Data);
            }
            catch (Exception error)
            {
                throw new SyncException("Remote manifest.json is corrupted.", error);
            }
            if (manifest.LibraryId != _store.LibraryId)
            {
                if (_store.ContentCount() > 1)
                {
                    throw new SyncException("This cloud folder belongs to another UDiary library.");
                }
                _store.AdoptLibraryId(manifest.LibraryId);
            }
            return manifest;
        }

        var created = new RemoteManifest { LibraryId = _store.LibraryId };
        var data = UDiaryJson.SerializeToUtf8Bytes(created);
        await CallAsync(() => _client.PutAsync(data, path, null, cancellationToken), cancellationToken);
        return created;
    }

    private async Task<EntryWire?> FetchEntryAsync(EntryId id, CancellationToken cancellationToken)
    {
        var response = await CallAsync(() => _client.GetAsync(EntryPath(id), cancellationToken), cancellationToken);
        if (response is null) return null;
        var plaintext = _vault.Open(response.Data, CryptoContext.ForEntry(id));
        return UDiaryJson.Deserialize<EntryWire>(plaintext);
    }

    private string EntryPath(EntryId id) => $"{_root}/entries/{id.Shard}/{id}.enc";

    private static ConflictSide Decide(DiaryEntry local, DiaryEntry remote, TimeSpan offset)
    {
        var localTime = local.UpdatedAt + offset;
        if (localTime > remote.UpdatedAt) return ConflictSide.Local;
        if (remote.UpdatedAt > localTime) return ConflictSide.Remote;
        return string.CompareOrdinal(local.DeviceId ?? "", remote.DeviceId ?? "") > 0
            ? ConflictSide.Local
            : ConflictSide.Remote;
    }

    private void Report(SyncProgress progress) => _progress?.Invoke(progress);

    private async Task<T> CallAsync<T>(Func<Task<T>> action, CancellationToken cancellationToken)
    {
        _requestsUsed++;
        var elapsed = DateTimeOffset.UtcNow - _lastRequestAt;
        if (elapsed < _requestInterval)
        {
            await Task.Delay(_requestInterval - elapsed, cancellationToken);
        }
        _lastRequestAt = DateTimeOffset.UtcNow;
        return await action();
    }

    private async Task CallAsync(Func<Task> action, CancellationToken cancellationToken)
    {
        await CallAsync(async () =>
        {
            await action();
            return 0;
        }, cancellationToken);
    }
}
