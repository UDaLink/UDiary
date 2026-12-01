using System.IO.Compression;
using System.Text.Json.Serialization;
using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Json;
using UDiary.Core.Storage;

namespace UDiary.Core.Backup;

public sealed class BackupException : Exception
{
    public BackupException(string message) : base(message) { }
    public BackupException(string message, Exception inner) : base(message, inner) { }
}

public sealed class BackupManifest
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("app")] public string App { get; set; } = "UDiary";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    [JsonPropertyName("entry_count")] public int EntryCount { get; set; }
    [JsonPropertyName("notebook_count")] public int NotebookCount { get; set; }
    [JsonPropertyName("tag_count")] public int TagCount { get; set; }
    [JsonPropertyName("kdf")] public KdfParameters Kdf { get; set; } = new();
    [JsonPropertyName("payload_file")] public string PayloadFile { get; set; } = "payload.enc";
}

public sealed class BackupPayload
{
    [JsonPropertyName("schema")] public int Schema { get; set; } = 1;
    [JsonPropertyName("exported_at")] public DateTimeOffset ExportedAt { get; set; } = DateTimeOffset.UtcNow;
    [JsonPropertyName("library_id")] public string LibraryId { get; set; } = "";
    [JsonPropertyName("device_id")] public string DeviceId { get; set; } = "";
    [JsonPropertyName("notebooks")] public List<NotebookWire> Notebooks { get; set; } = new();
    [JsonPropertyName("tags")] public List<TagWire> Tags { get; set; } = new();
    [JsonPropertyName("entries")] public List<EntryWire> Entries { get; set; } = new();
}

public sealed record BackupInspection(BackupManifest Manifest, BackupPayload Payload);

public sealed class BackupService
{
    private readonly DiaryStore _store;
    private readonly CryptoVault _vault;

    public BackupService(DiaryStore store, CryptoVault vault)
    {
        _store = store;
        _vault = vault;
    }

    public int Export(string path)
    {
        if (!_vault.IsUnlocked || _vault.Parameters is null)
        {
            throw new BackupException("The library is locked.");
        }

        var notebooks = _store.AllNotebooksForSync().Select(NotebookWire.From).ToList();
        var tags = _store.AllTagsForSync().Select(TagWire.From).ToList();
        var entries = _store.AllEntryRecords().Select(record => EntryWire.From(record.Entry)).ToList();
        var payload = new BackupPayload
        {
            ExportedAt = DateTimeOffset.UtcNow,
            LibraryId = _store.LibraryId,
            DeviceId = _store.DeviceId,
            Notebooks = notebooks,
            Tags = tags,
            Entries = entries,
        };

        var plaintext = UDiaryJson.SerializeToUtf8Bytes(payload);
        var sealedPayload = _vault.Seal(plaintext, CryptoContext.BackupPayload);
        var manifest = new BackupManifest
        {
            CreatedAt = DateTimeOffset.UtcNow,
            EntryCount = entries.Count,
            NotebookCount = notebooks.Count,
            TagCount = tags.Count,
            Kdf = _vault.Parameters.Clone(),
            PayloadFile = "payload.enc",
        };
        var manifestBytes = UDiaryJson.SerializeToUtf8Bytes(manifest, pretty: true);

        var fullPath = Path.GetFullPath(path);
        Directory.CreateDirectory(Path.GetDirectoryName(fullPath)!);
        var tempPath = fullPath + ".tmp";
        if (File.Exists(tempPath)) File.Delete(tempPath);

        using (var stream = new FileStream(tempPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        using (var archive = new ZipArchive(stream, ZipArchiveMode.Create, leaveOpen: false))
        {
            WriteEntry(archive, "manifest.json", manifestBytes);
            WriteEntry(archive, manifest.PayloadFile, sealedPayload);
        }
        File.Move(tempPath, fullPath, overwrite: true);
        return entries.Count;
    }

    public static BackupInspection Inspect(string path, string passphrase)
    {
        using var stream = File.OpenRead(path);
        using var archive = new ZipArchive(stream, ZipArchiveMode.Read, leaveOpen: false);
        var manifestEntry = archive.GetEntry("manifest.json")
            ?? throw new BackupException("The backup has no manifest.");
        var manifestBytes = ReadEntry(manifestEntry);
        BackupManifest manifest;
        try
        {
            manifest = UDiaryJson.Deserialize<BackupManifest>(manifestBytes);
        }
        catch (Exception error)
        {
            throw new BackupException("The backup manifest is invalid.", error);
        }
        if (manifest.Schema != 1)
        {
            throw new BackupException($"Unsupported backup schema {manifest.Schema}.");
        }

        var payloadEntry = archive.GetEntry(manifest.PayloadFile)
            ?? throw new BackupException("The backup has no payload.");
        var payloadBytes = ReadEntry(payloadEntry);

        byte[] key;
        try
        {
            key = KeyDerivation.DeriveKey(passphrase, manifest.Kdf);
        }
        catch (Exception error)
        {
            throw new BackupException("Wrong passphrase or corrupted backup.", error);
        }

        byte[] plaintext;
        try
        {
            plaintext = Envelope.Open(payloadBytes, key, CryptoContext.BackupPayload);
        }
        catch (Exception error)
        {
            throw new BackupException("Wrong passphrase or corrupted backup.", error);
        }

        BackupPayload payload;
        try
        {
            payload = UDiaryJson.Deserialize<BackupPayload>(plaintext);
        }
        catch (Exception error)
        {
            throw new BackupException("The backup payload is invalid.", error);
        }
        if (payload.Schema != 1)
        {
            throw new BackupException($"Unsupported backup payload schema {payload.Schema}.");
        }
        return new BackupInspection(manifest, payload);
    }

    public ImportReport Import(string path, string passphrase, bool adoptLibraryIdIfEmpty = false)
    {
        var inspection = Inspect(path, passphrase);
        if (adoptLibraryIdIfEmpty && _store.ContentCount() <= 1 &&
            !string.IsNullOrWhiteSpace(inspection.Payload.LibraryId) &&
            inspection.Payload.LibraryId != _store.LibraryId)
        {
            _store.AdoptLibraryId(inspection.Payload.LibraryId);
        }
        return _store.MergeImported(
            inspection.Payload.Notebooks,
            inspection.Payload.Tags,
            inspection.Payload.Entries);
    }

    private static void WriteEntry(ZipArchive archive, string name, byte[] bytes)
    {
        var entry = archive.CreateEntry(name, CompressionLevel.NoCompression);
        using var output = entry.Open();
        output.Write(bytes);
    }

    private static byte[] ReadEntry(ZipArchiveEntry entry)
    {
        using var input = entry.Open();
        using var output = new MemoryStream();
        input.CopyTo(output);
        return output.ToArray();
    }
}
