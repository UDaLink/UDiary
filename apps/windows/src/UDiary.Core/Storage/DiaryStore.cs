using System.Globalization;
using UDiary.Core.Crypto;
using UDiary.Core.Domain;
using UDiary.Core.Json;

namespace UDiary.Core.Storage;

public sealed record NotebookSummary(Notebook Notebook, int EntryCount, DateTimeOffset LastModified);

public sealed class EntryRecord
{
    public DiaryEntry Entry { get; set; } = new();
    public bool Dirty { get; set; }
    public int BaseRev { get; set; }
    public DateTimeOffset? LastSyncedAt { get; set; }
}

public enum ConflictSide
{
    Local,
    Remote,
}

public sealed class ConflictRecord
{
    public string Id { get; set; } = "";
    public EntryId EntryId { get; set; }
    public EntryWire Local { get; set; } = new();
    public EntryWire Remote { get; set; } = new();
    public ConflictSide Applied { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? ResolvedAt { get; set; }
    public bool IsOpen => ResolvedAt is null;
}

public sealed class ImportReport
{
    public int NotebooksAdded { get; set; }
    public int NotebooksUpdated { get; set; }
    public int TagsMerged { get; set; }
    public int EntriesAdded { get; set; }
    public int EntriesUpdated { get; set; }
    public int EntriesSkipped { get; set; }
}

/// <summary>
/// The local source of truth. All UI and sync access goes through this class;
/// JSON only appears at the sync and backup boundaries.
/// </summary>
public sealed class DiaryStore : IDisposable
{
    public Db Database { get; }
    public string DeviceId { get; }
    public string LibraryId { get; private set; }

    private DiaryStore(Db database, string deviceId, string libraryId)
    {
        Database = database;
        DeviceId = deviceId;
        LibraryId = libraryId;
    }

    public static DiaryStore Open(string path, string? defaultNotebookName = "我的日记")
    {
        var db = new Db(path);
        Schema.Migrate(db);
        var (deviceId, libraryId) = db.Write(executor =>
        {
            var device = Meta("device_id", executor) ?? Guid.NewGuid().ToString("D").ToLowerInvariant();
            if (Meta("device_id", executor) is null) SetMeta("device_id", device, executor);
            var library = Meta("library_id", executor) ?? Guid.NewGuid().ToString("D").ToLowerInvariant();
            if (Meta("library_id", executor) is null) SetMeta("library_id", library, executor);
            return (device, library);
        });
        var store = new DiaryStore(db, deviceId, libraryId);
        if (!string.IsNullOrWhiteSpace(defaultNotebookName)) store.Bootstrap(defaultNotebookName);
        return store;
    }

    public static string DefaultDatabasePath()
    {
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        return Path.Combine(local, "UDiary", "udiary.sqlite");
    }

    public NotebookId Bootstrap(string defaultNotebookName)
    {
        var alive = Notebooks();
        if (alive.Count > 0)
        {
            if (CurrentNotebookId() is null) SetCurrentNotebook(alive[0].Notebook.Id);
            return alive[0].Notebook.Id;
        }
        var notebook = CreateNotebook(defaultNotebookName);
        SetCurrentNotebook(notebook.Id);
        return notebook.Id;
    }

    public NotebookId? CurrentNotebookId()
    {
        var raw = ReadMeta("current_notebook_id");
        return NotebookId.TryParse(raw, out var id) ? id : null;
    }

    public void SetCurrentNotebook(NotebookId id) => WriteMeta("current_notebook_id", id.ToString());

    public List<NotebookSummary> Notebooks() => Database.Read(db =>
    {
        var rows = db.Query("""
            SELECT n.*,
                (SELECT COUNT(*) FROM entries e
                 WHERE e.notebook_id = n.id AND e.deleted_at IS NULL) AS entry_count,
                COALESCE((SELECT MAX(e.updated_at) FROM entries e
                 WHERE e.notebook_id = n.id AND e.deleted_at IS NULL), n.updated_at) AS last_modified
            FROM notebooks n
            WHERE n.deleted_at IS NULL
            ORDER BY n.sort_index ASC, n.created_at ASC;
            """);
        return rows.Select(row => new NotebookSummary(
            ReadNotebook(row),
            row.Int("entry_count"),
            row.Date("last_modified") ?? DateTimeOffset.UtcNow)).ToList();
    });

    public Notebook CreateNotebook(string name)
    {
        var trimmed = (name ?? "").Trim();
        var notebook = new Notebook
        {
            Name = string.IsNullOrEmpty(trimmed) ? "未命名" : trimmed,
            SortIndex = NextNotebookSortIndex(),
            Rev = 1,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow,
        };
        Database.Write(db =>
        {
            db.Execute("""
                INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty)
                VALUES (@p0, @p1, @p2, @p3, @p4, 1, 1);
                """,
                notebook.Id.ToString(), notebook.Name, notebook.CreatedAt, notebook.UpdatedAt, notebook.SortIndex);
            SetMeta("notebooks_dirty", "1", db);
        });
        return notebook;
    }

    public void RenameNotebook(NotebookId id, string name)
    {
        var trimmed = (name ?? "").Trim();
        if (trimmed.Length == 0) return;
        Database.Write(db =>
        {
            db.Execute("UPDATE notebooks SET name = @p0, updated_at = @p1, dirty = 1 WHERE id = @p2;",
                trimmed, DateTimeOffset.UtcNow, id.ToString());
            SetMeta("notebooks_dirty", "1", db);
        });
    }

    public void DeleteNotebook(NotebookId id)
    {
        Database.Write(db =>
        {
            var now = DateTimeOffset.UtcNow;
            db.Execute("UPDATE notebooks SET deleted_at = @p0, updated_at = @p1, dirty = 1 WHERE id = @p2;",
                now, now, id.ToString());
            db.Execute("""
                UPDATE entries SET deleted_at = @p0, updated_at = @p1, dirty = 1, rev = rev + 1
                WHERE notebook_id = @p2 AND deleted_at IS NULL;
                """, now, now, id.ToString());
            SetMeta("notebooks_dirty", "1", db);
        });
        if (CurrentNotebookId() == id)
        {
            var next = Notebooks().FirstOrDefault();
            if (next is not null) SetCurrentNotebook(next.Notebook.Id);
        }
    }

    public List<Notebook> AllNotebooksForSync() => Database.Read(db =>
        db.Query("SELECT * FROM notebooks ORDER BY created_at ASC;").Select(ReadNotebook).ToList());

    public Notebook? NotebookRecord(NotebookId id) => Database.Read(db =>
    {
        var row = db.Query("SELECT * FROM notebooks WHERE id = @p0;", id.ToString()).FirstOrDefault();
        return row is null ? null : ReadNotebook(row);
    });

    public List<DiaryEntry> Entries(NotebookId notebookId, int limit = 500, int offset = 0) => Database.Read(db =>
    {
        var rows = db.Query("""
            SELECT * FROM entries
            WHERE notebook_id = @p0 AND deleted_at IS NULL
            ORDER BY dated_at DESC, created_at DESC
            LIMIT @p1 OFFSET @p2;
            """, notebookId.ToString(), limit, offset);
        return AttachTags(rows.Select(ReadEntry).ToList(), db);
    });

    public List<DiaryEntry> AllEntries(int limit = 1000, int offset = 0) => Database.Read(db =>
    {
        var rows = db.Query("""
            SELECT * FROM entries
            WHERE deleted_at IS NULL
            ORDER BY dated_at DESC, created_at DESC
            LIMIT @p0 OFFSET @p1;
            """, limit, offset);
        return AttachTags(rows.Select(ReadEntry).ToList(), db);
    });

    public List<DiaryEntry> EntriesTagged(TagId tagId, int limit = 500, int offset = 0) => Database.Read(db =>
    {
        var rows = db.Query("""
            SELECT e.* FROM entries e
            JOIN entry_tags et ON et.entry_id = e.id
            WHERE et.tag_id = @p0 AND e.deleted_at IS NULL
            ORDER BY e.dated_at DESC, e.created_at DESC
            LIMIT @p1 OFFSET @p2;
            """, tagId.ToString(), limit, offset);
        return AttachTags(rows.Select(ReadEntry).ToList(), db);
    });

    public DiaryEntry? Entry(EntryId id) => Database.Read(db =>
    {
        var row = db.Query("SELECT * FROM entries WHERE id = @p0;", id.ToString()).FirstOrDefault();
        if (row is null) return null;
        return AttachTags(new List<DiaryEntry> { ReadEntry(row) }, db).FirstOrDefault();
    });

    public DiaryEntry CreateEntry(NotebookId notebookId, string body = "", DateTimeOffset? datedAt = null,
        IEnumerable<TagId>? tagIds = null)
    {
        var now = DateTimeOffset.UtcNow;
        var entry = new DiaryEntry
        {
            NotebookId = notebookId,
            Body = body,
            DatedAt = datedAt ?? now,
            CreatedAt = now,
            UpdatedAt = now,
            TagIds = tagIds?.Distinct().ToList() ?? new List<TagId>(),
            Rev = 1,
            DeviceId = DeviceId,
        };
        Database.Write(db =>
        {
            db.Execute("""
                INSERT INTO entries
                    (id, notebook_id, body, dated_at, created_at, updated_at, rev, dirty, device_id, attachments)
                VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 1, @p6, '[]');
                """, entry.Id.ToString(), notebookId.ToString(), body, entry.DatedAt, now, now, DeviceId);
            ReplaceTags(entry.Id, entry.TagIds, db);
            TouchNotebook(notebookId, now, db);
        });
        return entry;
    }

    public DiaryEntry? UpdateEntry(EntryId id, string? body = null, NotebookId? notebookId = null,
        DateTimeOffset? datedAt = null, IEnumerable<TagId>? tagIds = null)
    {
        var now = DateTimeOffset.UtcNow;
        var changed = Database.Write(db =>
        {
            var row = db.Query("SELECT * FROM entries WHERE id = @p0;", id.ToString()).FirstOrDefault();
            if (row is null) return false;
            var current = ReadEntry(row);
            var newNotebook = notebookId ?? current.NotebookId;
            var newDate = datedAt ?? current.DatedAt;
            db.Execute("""
                UPDATE entries
                SET body = @p0, notebook_id = @p1, dated_at = @p2, updated_at = @p3,
                    rev = rev + 1, dirty = 1
                WHERE id = @p4;
                """, body ?? current.Body, newNotebook.ToString(), newDate, now, id.ToString());
            if (tagIds is not null) ReplaceTags(id, tagIds.Distinct().ToList(), db);
            TouchNotebook(newNotebook, now, db);
            if (newNotebook != current.NotebookId) TouchNotebook(current.NotebookId, now, db);
            return true;
        });
        return changed ? Entry(id) : null;
    }

    public void DeleteEntry(EntryId id)
    {
        var now = DateTimeOffset.UtcNow;
        Database.Write(db =>
        {
            db.Execute("""
                UPDATE entries SET deleted_at = @p0, updated_at = @p1, dirty = 1, rev = rev + 1
                WHERE id = @p2;
                """, now, now, id.ToString());
            var notebookRaw = db.ScalarString("SELECT notebook_id FROM entries WHERE id = @p0;", id.ToString());
            if (NotebookId.TryParse(notebookRaw, out var notebookId)) TouchNotebook(notebookId, now, db);
        });
    }

    public void RestoreEntry(EntryId id)
    {
        var now = DateTimeOffset.UtcNow;
        Database.Write(db =>
        {
            var row = db.Query("SELECT * FROM entries WHERE id = @p0;", id.ToString()).FirstOrDefault();
            if (row is null) return;
            var entry = ReadEntry(row);
            db.Execute("UPDATE notebooks SET deleted_at = NULL, updated_at = @p0, dirty = 1 WHERE id = @p1;",
                now, entry.NotebookId.ToString());
            db.Execute("""
                UPDATE entries SET deleted_at = NULL, updated_at = @p0, dirty = 1, rev = rev + 1
                WHERE id = @p1;
                """, now, id.ToString());
            SetMeta("notebooks_dirty", "1", db);
        });
    }

    public List<DiaryEntry> DeletedEntries(int limit = 200) => Database.Read(db =>
        db.Query("SELECT * FROM entries WHERE deleted_at IS NOT NULL ORDER BY deleted_at DESC LIMIT @p0;", limit)
            .Select(ReadEntry).ToList());

    public void HardDeleteEntry(EntryId id) => Database.Write(db =>
        db.Execute("DELETE FROM entries WHERE id = @p0;", id.ToString()));

    public void PurgeTrash(int days = 30)
    {
        var cutoff = DateTimeOffset.UtcNow.AddDays(-days);
        Database.Write(db => db.Execute(
            "DELETE FROM entries WHERE deleted_at IS NOT NULL AND deleted_at < @p0;", cutoff));
    }

    public List<DiaryEntry> Search(string rawQuery, int limit = 100)
    {
        var query = (rawQuery ?? "").Trim();
        if (query.Length == 0) return new List<DiaryEntry>();
        return Database.Read(db =>
        {
            var found = new Dictionary<EntryId, DiaryEntry>();
            var order = new List<EntryId>();
            void Append(IEnumerable<DiaryEntry> entries)
            {
                foreach (var entry in entries)
                {
                    if (found.ContainsKey(entry.Id)) continue;
                    found[entry.Id] = entry;
                    order.Add(entry.Id);
                }
            }

            if (query.Length >= 3)
            {
                var escaped = "\"" + query.Replace("\"", "\"\"", StringComparison.Ordinal) + "\"";
                Append(db.Query("""
                    SELECT e.* FROM entries_fts f
                    JOIN entries e ON e.rowid = f.rowid
                    WHERE entries_fts MATCH @p0 AND e.deleted_at IS NULL
                    ORDER BY e.dated_at DESC LIMIT @p1;
                    """, escaped, limit).Select(ReadEntry));
            }
            else
            {
                Append(db.Query("""
                    SELECT * FROM entries
                    WHERE deleted_at IS NULL AND body LIKE @p0
                    ORDER BY dated_at DESC LIMIT @p1;
                    """, $"%{query}%", limit).Select(ReadEntry));
            }

            Append(db.Query("""
                SELECT e.* FROM entries e
                JOIN entry_tags et ON et.entry_id = e.id
                JOIN tags t ON t.id = et.tag_id
                WHERE e.deleted_at IS NULL AND t.deleted_at IS NULL AND t.name LIKE @p0
                ORDER BY e.dated_at DESC LIMIT @p1;
                """, $"%{query}%", limit).Select(ReadEntry));

            Append(db.Query("""
                SELECT e.* FROM entries e
                JOIN notebooks n ON n.id = e.notebook_id
                WHERE e.deleted_at IS NULL AND n.deleted_at IS NULL AND n.name LIKE @p0
                ORDER BY e.dated_at DESC LIMIT @p1;
                """, $"%{query}%", limit).Select(ReadEntry));

            return AttachTags(order.Select(id => found[id]).ToList(), db);
        });
    }

    public List<Tag> Tags() => Database.Read(db =>
        db.Query("SELECT * FROM tags WHERE deleted_at IS NULL ORDER BY name COLLATE NOCASE ASC;")
            .Select(ReadTag).ToList());

    public List<Tag> AllTagsForSync() => Database.Read(db =>
        db.Query("SELECT * FROM tags ORDER BY created_at ASC;").Select(ReadTag).ToList());

    public Tag? EnsureTag(string rawName)
    {
        var name = (rawName ?? "").Trim();
        if (name.Length == 0) return null;
        var normalized = NormalizeTag(name);
        return Database.Write(db =>
        {
            var row = db.Query("SELECT * FROM tags WHERE normalized_name = @p0;", normalized).FirstOrDefault();
            if (row is not null)
            {
                var tag = ReadTag(row);
                if (tag.DeletedAt is not null)
                {
                    var now = DateTimeOffset.UtcNow;
                    db.Execute("UPDATE tags SET deleted_at = NULL, name = @p0, updated_at = @p1, dirty = 1 WHERE id = @p2;",
                        name, now, tag.Id.ToString());
                    tag.Name = name;
                    tag.DeletedAt = null;
                    tag.UpdatedAt = now;
                }
                SetMeta("tags_dirty", "1", db);
                return tag;
            }

            var created = new Tag { Name = name, Rev = 1, CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow };
            db.Execute("""
                INSERT INTO tags (id, name, normalized_name, created_at, updated_at, rev, dirty)
                VALUES (@p0, @p1, @p2, @p3, @p4, 1, 1);
                """, created.Id.ToString(), created.Name, normalized, created.CreatedAt, created.UpdatedAt);
            SetMeta("tags_dirty", "1", db);
            return created;
        });
    }

    public void RenameTag(TagId id, string rawName)
    {
        var name = (rawName ?? "").Trim();
        if (name.Length == 0) return;
        Database.Write(db =>
        {
            db.Execute("UPDATE tags SET name = @p0, normalized_name = @p1, updated_at = @p2, dirty = 1 WHERE id = @p3;",
                name, NormalizeTag(name), DateTimeOffset.UtcNow, id.ToString());
            SetMeta("tags_dirty", "1", db);
        });
    }

    public void DeleteTag(TagId id)
    {
        Database.Write(db =>
        {
            var now = DateTimeOffset.UtcNow;
            db.Execute("UPDATE tags SET deleted_at = @p0, updated_at = @p1, dirty = 1 WHERE id = @p2;",
                now, now, id.ToString());
            SetMeta("tags_dirty", "1", db);
        });
    }

    public void SaveDraft(EntryId entryId, string body)
    {
        Database.Write(db => db.Execute("""
            INSERT INTO drafts (entry_id, body, updated_at) VALUES (@p0, @p1, @p2)
            ON CONFLICT(entry_id) DO UPDATE SET body = excluded.body, updated_at = excluded.updated_at;
            """, entryId.ToString(), body, DateTimeOffset.UtcNow));
    }

    public string? Draft(EntryId entryId) => Database.Read(db =>
        db.Query("SELECT body FROM drafts WHERE entry_id = @p0;", entryId.ToString()).FirstOrDefault()?.String("body"));

    public void ClearDraft(EntryId entryId) => Database.Write(db =>
        db.Execute("DELETE FROM drafts WHERE entry_id = @p0;", entryId.ToString()));

    public void RecordConflict(EntryWire local, EntryWire remote, ConflictSide applied)
    {
        Database.Write(db => db.Execute("""
            INSERT INTO conflicts (id, entry_id, local_payload, remote_payload, applied_side, created_at)
            VALUES (@p0, @p1, @p2, @p3, @p4, @p5);
            """, Guid.NewGuid().ToString("D").ToLowerInvariant(), local.Id.ToString(),
            UDiaryJson.Serialize(local), UDiaryJson.Serialize(remote),
            applied == ConflictSide.Local ? "local" : "remote", DateTimeOffset.UtcNow));
    }

    public List<ConflictRecord> OpenConflicts() => Database.Read(db =>
        db.Query("SELECT * FROM conflicts WHERE resolved_at IS NULL ORDER BY created_at DESC;")
            .Select(ReadConflict).Where(item => item is not null).Cast<ConflictRecord>().ToList());

    public void ResolveConflict(string id, ConflictSide keep)
    {
        Database.Write(db =>
        {
            var row = db.Query("SELECT * FROM conflicts WHERE id = @p0 AND resolved_at IS NULL;", id).FirstOrDefault();
            if (row is null) return;
            var local = UDiaryJson.Deserialize<EntryWire>(row.String("local_payload") ?? "{}");
            var remote = UDiaryJson.Deserialize<EntryWire>(row.String("remote_payload") ?? "{}");
            var payload = keep == ConflictSide.Local ? local : remote;
            var now = DateTimeOffset.UtcNow;
            db.Execute("""
                UPDATE entries SET body = @p0, notebook_id = @p1, dated_at = @p2, updated_at = @p3,
                    deleted_at = @p4, dirty = 1, rev = rev + 1
                WHERE id = @p5;
                """, payload.Body, payload.NotebookId.ToString(), payload.DatedAt, now, payload.DeletedAt, payload.Id.ToString());
            ReplaceTags(payload.Id, payload.TagIds, db);
            db.Execute("UPDATE conflicts SET resolved_at = @p0 WHERE id = @p1;", now, id);
            db.Execute("DELETE FROM drafts WHERE entry_id = @p0;", payload.Id.ToString());
        });
    }

    public List<EntryRecord> AllEntryRecords() => Database.Read(db =>
    {
        var rows = db.Query("SELECT * FROM entries ORDER BY created_at ASC;");
        var entries = AttachTags(rows.Select(ReadEntry).ToList(), db);
        return rows.Select((row, index) => new EntryRecord
        {
            Entry = entries[index],
            Dirty = row.Bool("dirty"),
            BaseRev = row.Int("base_rev"),
            LastSyncedAt = row.Date("last_synced_at"),
        }).ToList();
    });

    public EntryRecord? EntryRecord(EntryId id) => Database.Read(db =>
    {
        var row = db.Query("SELECT * FROM entries WHERE id = @p0;", id.ToString()).FirstOrDefault();
        if (row is null) return null;
        var entry = AttachTags(new List<DiaryEntry> { ReadEntry(row) }, db).First();
        return new EntryRecord
        {
            Entry = entry,
            Dirty = row.Bool("dirty"),
            BaseRev = row.Int("base_rev"),
            LastSyncedAt = row.Date("last_synced_at"),
        };
    });

    public void MarkEntrySynced(EntryId id, int rev)
    {
        Database.Write(db => db.Execute("""
            UPDATE entries SET rev = @p0, base_rev = @p1, dirty = 0, last_synced_at = @p2
            WHERE id = @p3;
            """, rev, rev, DateTimeOffset.UtcNow, id.ToString()));
    }

    public void MarkEntrySyncedIfUnchanged(EntryId id, int rev, DateTimeOffset expectedUpdatedAt)
    {
        Database.Write(db => db.Execute("""
            UPDATE entries SET rev = @p0, base_rev = @p1, dirty = 0, last_synced_at = @p2
            WHERE id = @p3 AND ABS(updated_at - @p4) < 0.001;
            """, rev, rev, DateTimeOffset.UtcNow, id.ToString(), expectedUpdatedAt));
    }

    public void ApplyRemoteEntry(DiaryEntry entry)
    {
        Database.Write(db =>
        {
            db.Execute("""
                INSERT OR IGNORE INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty)
                VALUES (@p0, @p1, @p2, @p3, 0, 1, 1);
                """, entry.NotebookId.ToString(), "恢复的日记本", entry.CreatedAt, DateTimeOffset.UtcNow);
            db.Execute("""
                INSERT INTO entries
                    (id, notebook_id, body, dated_at, created_at, updated_at, deleted_at,
                     rev, base_rev, dirty, device_id, attachments, last_synced_at)
                VALUES (@p0, @p1, @p2, @p3, @p4, @p5, @p6, @p7, @p8, 0, @p9, @p10, @p11)
                ON CONFLICT(id) DO UPDATE SET
                    notebook_id = excluded.notebook_id,
                    body = excluded.body,
                    dated_at = excluded.dated_at,
                    created_at = excluded.created_at,
                    updated_at = excluded.updated_at,
                    deleted_at = excluded.deleted_at,
                    rev = excluded.rev,
                    base_rev = excluded.base_rev,
                    dirty = 0,
                    device_id = excluded.device_id,
                    attachments = excluded.attachments,
                    last_synced_at = excluded.last_synced_at;
                """, entry.Id.ToString(), entry.NotebookId.ToString(), entry.Body, entry.DatedAt,
                entry.CreatedAt, entry.UpdatedAt, entry.DeletedAt, entry.Rev, entry.Rev,
                entry.DeviceId ?? "", UDiaryJson.Serialize(entry.Attachments), DateTimeOffset.UtcNow);
            ReplaceTags(entry.Id, entry.TagIds, db);
        });
    }

    public (int Revision, bool Dirty) NotebookSyncState() => Database.Read(db =>
        (int.TryParse(Meta("notebooks_rev", db) ?? "0", out var revision) ? revision : 0,
            (Meta("notebooks_dirty", db) ?? "0") == "1"));

    public (int Revision, bool Dirty) TagSyncState() => Database.Read(db =>
        (int.TryParse(Meta("tags_rev", db) ?? "0", out var revision) ? revision : 0,
            (Meta("tags_dirty", db) ?? "0") == "1"));

    public void MarkNotebooksSynced(int revision, bool dirty)
    {
        Database.Write(db =>
        {
            SetMeta("notebooks_rev", revision.ToString(CultureInfo.InvariantCulture), db);
            SetMeta("notebooks_dirty", dirty ? "1" : "0", db);
        });
    }

    public void MarkTagsSynced(int revision, bool dirty)
    {
        Database.Write(db =>
        {
            SetMeta("tags_rev", revision.ToString(CultureInfo.InvariantCulture), db);
            SetMeta("tags_dirty", dirty ? "1" : "0", db);
        });
    }

    public bool HasDirtyNotebooks() => Database.Read(db =>
        db.ScalarLong("SELECT COUNT(*) FROM notebooks WHERE dirty = 1;") > 0);

    public bool HasDirtyTags() => Database.Read(db =>
        db.ScalarLong("SELECT COUNT(*) FROM tags WHERE dirty = 1;") > 0);

    public void ResolveConflictKeepingLocal(EntryId id, int remoteRev)
    {
        Database.Write(db => db.Execute("""
            UPDATE entries SET dirty = 1, base_rev = @p0, rev = MAX(rev, @p1)
            WHERE id = @p2;
            """, remoteRev, remoteRev + 1, id.ToString()));
    }

    public void ApplyRemoteNotebooks(IEnumerable<NotebookWire> wire)
    {
        Database.Write(db =>
        {
            foreach (var item in wire)
            {
                var row = db.Query("SELECT * FROM notebooks WHERE id = @p0;", item.Id.ToString()).FirstOrDefault();
                if (row is null)
                {
                    db.Execute("""
                        INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, deleted_at, rev, dirty)
                        VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 0);
                        """, item.Id.ToString(), item.Name, item.CreatedAt, item.UpdatedAt, item.SortIndex, item.DeletedAt);
                    continue;
                }
                var local = ReadNotebook(row);
                if (row.Bool("dirty") && item.UpdatedAt <= local.UpdatedAt) continue;
                db.Execute("""
                    UPDATE notebooks SET name = @p0, created_at = @p1, updated_at = @p2, sort_index = @p3,
                        deleted_at = @p4, dirty = 0
                    WHERE id = @p5;
                    """, item.Name, item.CreatedAt, item.UpdatedAt, item.SortIndex, item.DeletedAt, item.Id.ToString());
            }
        });
    }

    public void ApplyRemoteTags(IEnumerable<TagWire> wire)
    {
        Database.Write(db =>
        {
            foreach (var item in wire)
            {
                var row = db.Query("SELECT * FROM tags WHERE id = @p0;", item.Id.ToString()).FirstOrDefault();
                if (row is not null)
                {
                    var local = ReadTag(row);
                    if (row.Bool("dirty") && item.UpdatedAt <= local.UpdatedAt) continue;
                    db.Execute("""
                        UPDATE tags SET name = @p0, normalized_name = @p1, created_at = @p2, updated_at = @p3,
                            deleted_at = @p4, dirty = 0
                        WHERE id = @p5;
                        """, item.Name, NormalizeTag(item.Name), item.CreatedAt, item.UpdatedAt, item.DeletedAt, item.Id.ToString());
                }
                else
                {
                    db.Execute("""
                        INSERT INTO tags (id, name, normalized_name, created_at, updated_at, deleted_at, rev, dirty)
                        VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 0);
                        """, item.Id.ToString(), item.Name, NormalizeTag(item.Name), item.CreatedAt, item.UpdatedAt, item.DeletedAt);
                }
            }
        });
    }

    public string? LibraryMeta(string key) => ReadMeta(key);
    public void SetLibraryMeta(string key, string value) => WriteMeta(key, value);

    public void AdoptLibraryId(string id)
    {
        WriteMeta("library_id", id);
        LibraryId = id;
    }

    public int ContentCount() => Database.Read(db =>
        (int)db.ScalarLong("SELECT (SELECT COUNT(*) FROM entries) + (SELECT COUNT(*) FROM notebooks);"));

    public ImportReport MergeImported(IEnumerable<NotebookWire> notebooks, IEnumerable<TagWire> tags,
        IEnumerable<EntryWire> entries)
    {
        return Database.Write(db =>
        {
            var report = new ImportReport();

            foreach (var item in notebooks)
            {
                var row = db.Query("SELECT * FROM notebooks WHERE id = @p0;", item.Id.ToString()).FirstOrDefault();
                if (row is not null)
                {
                    var local = ReadNotebook(row);
                    if (item.UpdatedAt <= local.UpdatedAt) continue;
                    db.Execute("""
                        UPDATE notebooks SET name = @p0, created_at = @p1, updated_at = @p2,
                            sort_index = @p3, deleted_at = @p4, dirty = 1
                        WHERE id = @p5;
                        """, item.Name, item.CreatedAt, item.UpdatedAt, item.SortIndex, item.DeletedAt, item.Id.ToString());
                    report.NotebooksUpdated++;
                }
                else
                {
                    db.Execute("""
                        INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, deleted_at, rev, dirty)
                        VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 1);
                        """, item.Id.ToString(), item.Name, item.CreatedAt, item.UpdatedAt, item.SortIndex, item.DeletedAt);
                    report.NotebooksAdded++;
                }
            }

            var tagMap = new Dictionary<TagId, TagId>();
            foreach (var item in tags)
            {
                var byName = db.Query("SELECT * FROM tags WHERE normalized_name = @p0 AND deleted_at IS NULL;",
                    NormalizeTag(item.Name)).FirstOrDefault();
                if (byName is not null)
                {
                    tagMap[item.Id] = ReadTag(byName).Id;
                    report.TagsMerged++;
                    continue;
                }

                var byId = db.Query("SELECT * FROM tags WHERE id = @p0;", item.Id.ToString()).FirstOrDefault();
                if (byId is not null)
                {
                    var local = ReadTag(byId);
                    if (item.UpdatedAt > local.UpdatedAt)
                    {
                        db.Execute("""
                            UPDATE tags SET name = @p0, normalized_name = @p1, updated_at = @p2,
                                deleted_at = @p3, dirty = 1
                            WHERE id = @p4;
                            """, item.Name, NormalizeTag(item.Name), item.UpdatedAt, item.DeletedAt, item.Id.ToString());
                    }
                }
                else
                {
                    db.Execute("""
                        INSERT INTO tags (id, name, normalized_name, created_at, updated_at, deleted_at, rev, dirty)
                        VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 1);
                        """, item.Id.ToString(), item.Name, NormalizeTag(item.Name), item.CreatedAt, item.UpdatedAt, item.DeletedAt);
                }
                tagMap[item.Id] = item.Id;
                report.TagsMerged++;
            }

            foreach (var item in entries)
            {
                var mappedTags = item.TagIds.Where(tagMap.ContainsKey).Select(id => tagMap[id]).ToList();
                var row = db.Query("SELECT * FROM entries WHERE id = @p0;", item.Id.ToString()).FirstOrDefault();
                if (row is not null)
                {
                    var local = ReadEntry(row);
                    if (item.UpdatedAt <= local.UpdatedAt)
                    {
                        report.EntriesSkipped++;
                        continue;
                    }
                    db.Execute("""
                        UPDATE entries SET notebook_id = @p0, body = @p1, dated_at = @p2, created_at = @p3,
                            updated_at = @p4, deleted_at = @p5, rev = rev + 1, dirty = 1, attachments = @p6
                        WHERE id = @p7;
                        """, item.NotebookId.ToString(), item.Body, item.DatedAt, item.CreatedAt, item.UpdatedAt,
                        item.DeletedAt, UDiaryJson.Serialize(item.Attachments), item.Id.ToString());
                    ReplaceTags(item.Id, mappedTags, db);
                    report.EntriesUpdated++;
                }
                else
                {
                    if (item.DeletedAt is not null)
                    {
                        report.EntriesSkipped++;
                        continue;
                    }
                    db.Execute("""
                        INSERT OR IGNORE INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty)
                        VALUES (@p0, @p1, @p2, @p3, 0, 1, 1);
                        """, item.NotebookId.ToString(), "导入的日记本", item.CreatedAt, item.UpdatedAt);
                    db.Execute("""
                        INSERT INTO entries
                            (id, notebook_id, body, dated_at, created_at, updated_at, rev, dirty,
                             device_id, attachments)
                        VALUES (@p0, @p1, @p2, @p3, @p4, @p5, 1, 1, @p6, @p7);
                        """, item.Id.ToString(), item.NotebookId.ToString(), item.Body, item.DatedAt,
                        item.CreatedAt, item.UpdatedAt, DeviceId, UDiaryJson.Serialize(item.Attachments));
                    ReplaceTags(item.Id, mappedTags, db);
                    report.EntriesAdded++;
                }
            }

            SetMeta("notebooks_dirty", "1", db);
            SetMeta("tags_dirty", "1", db);
            return report;
        });
    }

    private int NextNotebookSortIndex() => Database.Read(db =>
        (int)db.ScalarLong("SELECT COALESCE(MAX(sort_index), 0) + 1 FROM notebooks;"));

    private string? ReadMeta(string key) => Database.Read(db => Meta(key, db));
    private void WriteMeta(string key, string value) => Database.Write(db => SetMeta(key, value, db));

    private static string? Meta(string key, Db db) =>
        db.Query("SELECT value FROM meta WHERE key = @p0;", key).FirstOrDefault()?.String("value");

    private static void SetMeta(string key, string value, Db db) =>
        db.Execute("""
            INSERT INTO meta (key, value) VALUES (@p0, @p1)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """, key, value);

    private static Notebook ReadNotebook(DbRow row) => new()
    {
        Id = NotebookId.TryParse(row.String("id"), out var id) ? id : NotebookId.New(),
        Name = row.String("name") ?? "",
        CreatedAt = row.Date("created_at") ?? DateTimeOffset.UtcNow,
        UpdatedAt = row.Date("updated_at") ?? DateTimeOffset.UtcNow,
        SortIndex = row.Int("sort_index"),
        DeletedAt = row.Date("deleted_at"),
        Rev = row.Int("rev"),
    };

    private static Tag ReadTag(DbRow row) => new()
    {
        Id = TagId.TryParse(row.String("id"), out var id) ? id : TagId.New(),
        Name = row.String("name") ?? "",
        CreatedAt = row.Date("created_at") ?? DateTimeOffset.UtcNow,
        UpdatedAt = row.Date("updated_at") ?? DateTimeOffset.UtcNow,
        DeletedAt = row.Date("deleted_at"),
        Rev = row.Int("rev"),
    };

    private static DiaryEntry ReadEntry(DbRow row)
    {
        var attachments = new List<Attachment>();
        var rawAttachments = row.String("attachments");
        if (!string.IsNullOrWhiteSpace(rawAttachments))
        {
            try { attachments = UDiaryJson.Deserialize<List<Attachment>>(rawAttachments); }
            catch { attachments = new List<Attachment>(); }
        }
        return new DiaryEntry
        {
            Id = EntryId.TryParse(row.String("id"), out var id) ? id : EntryId.New(),
            NotebookId = NotebookId.TryParse(row.String("notebook_id"), out var notebookId) ? notebookId : NotebookId.New(),
            Body = row.String("body") ?? "",
            DatedAt = row.Date("dated_at") ?? DateTimeOffset.UtcNow,
            CreatedAt = row.Date("created_at") ?? DateTimeOffset.UtcNow,
            UpdatedAt = row.Date("updated_at") ?? DateTimeOffset.UtcNow,
            DeletedAt = row.Date("deleted_at"),
            Rev = row.Int("rev"),
            DeviceId = row.String("device_id"),
            Attachments = attachments,
        };
    }

    private static List<DiaryEntry> AttachTags(List<DiaryEntry> entries, Db db)
    {
        if (entries.Count == 0) return entries;
        var ids = entries.Select(entry => entry.Id.ToString()).ToHashSet(StringComparer.Ordinal);
        var rows = db.Query("SELECT entry_id, tag_id FROM entry_tags;");
        var map = new Dictionary<string, List<TagId>>(StringComparer.Ordinal);
        foreach (var row in rows)
        {
            var entryId = row.String("entry_id");
            if (entryId is null || !ids.Contains(entryId)) continue;
            if (!TagId.TryParse(row.String("tag_id"), out var tagId)) continue;
            if (!map.TryGetValue(entryId, out var list)) map[entryId] = list = new List<TagId>();
            list.Add(tagId);
        }
        foreach (var entry in entries)
        {
            entry.TagIds = map.TryGetValue(entry.Id.ToString(), out var tags) ? tags : new List<TagId>();
        }
        return entries;
    }

    private static void ReplaceTags(EntryId entryId, IEnumerable<TagId> tagIds, Db db)
    {
        db.Execute("DELETE FROM entry_tags WHERE entry_id = @p0;", entryId.ToString());
        foreach (var tagId in tagIds.Distinct())
        {
            db.Execute("INSERT OR IGNORE INTO entry_tags (entry_id, tag_id) VALUES (@p0, @p1);",
                entryId.ToString(), tagId.ToString());
        }
    }

    private static void TouchNotebook(NotebookId id, DateTimeOffset date, Db db) =>
        db.Execute("UPDATE notebooks SET updated_at = @p0 WHERE id = @p1;", date, id.ToString());

    private static string NormalizeTag(string name) => name.Trim().ToLowerInvariant();

    private static ConflictRecord? ReadConflict(DbRow row)
    {
        if (!EntryId.TryParse(row.String("entry_id"), out var entryId)) return null;
        try
        {
            var applied = (row.String("applied_side") ?? "").Equals("local", StringComparison.Ordinal)
                ? ConflictSide.Local
                : ConflictSide.Remote;
            return new ConflictRecord
            {
                Id = row.String("id") ?? "",
                EntryId = entryId,
                Local = UDiaryJson.Deserialize<EntryWire>(row.String("local_payload") ?? "{}"),
                Remote = UDiaryJson.Deserialize<EntryWire>(row.String("remote_payload") ?? "{}"),
                Applied = applied,
                CreatedAt = row.Date("created_at") ?? DateTimeOffset.UtcNow,
                ResolvedAt = row.Date("resolved_at"),
            };
        }
        catch
        {
            return null;
        }
    }

    public void Dispose() => Database.Dispose();
}
