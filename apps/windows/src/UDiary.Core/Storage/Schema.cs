namespace UDiary.Core.Storage;

public static class Schema
{
    public const int CurrentVersion = 1;

    public const string V1 = """
        CREATE TABLE IF NOT EXISTS notebooks (
            id TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            sort_index INTEGER NOT NULL DEFAULT 0,
            deleted_at REAL,
            rev INTEGER NOT NULL DEFAULT 0,
            base_rev INTEGER NOT NULL DEFAULT 0,
            dirty INTEGER NOT NULL DEFAULT 1
        );
        CREATE INDEX IF NOT EXISTS idx_notebooks_alive ON notebooks(deleted_at);

        CREATE TABLE IF NOT EXISTS tags (
            id TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            deleted_at REAL,
            rev INTEGER NOT NULL DEFAULT 0,
            base_rev INTEGER NOT NULL DEFAULT 0,
            dirty INTEGER NOT NULL DEFAULT 1
        );
        CREATE UNIQUE INDEX IF NOT EXISTS idx_tags_alive_name
            ON tags(normalized_name) WHERE deleted_at IS NULL;

        CREATE TABLE IF NOT EXISTS entries (
            id TEXT PRIMARY KEY NOT NULL,
            notebook_id TEXT NOT NULL REFERENCES notebooks(id) ON DELETE CASCADE,
            body TEXT NOT NULL DEFAULT '',
            dated_at REAL NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            deleted_at REAL,
            rev INTEGER NOT NULL DEFAULT 0,
            base_rev INTEGER NOT NULL DEFAULT 0,
            dirty INTEGER NOT NULL DEFAULT 1,
            device_id TEXT,
            attachments TEXT NOT NULL DEFAULT '[]',
            last_synced_at REAL
        );
        CREATE INDEX IF NOT EXISTS idx_entries_notebook_date
            ON entries(notebook_id, dated_at DESC);
        CREATE INDEX IF NOT EXISTS idx_entries_deleted ON entries(deleted_at);
        CREATE INDEX IF NOT EXISTS idx_entries_dirty ON entries(dirty) WHERE dirty = 1;

        CREATE TABLE IF NOT EXISTS entry_tags (
            entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
            tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
            PRIMARY KEY (entry_id, tag_id)
        );
        CREATE INDEX IF NOT EXISTS idx_entry_tags_tag ON entry_tags(tag_id);

        CREATE TABLE IF NOT EXISTS drafts (
            entry_id TEXT PRIMARY KEY NOT NULL,
            body TEXT NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS conflicts (
            id TEXT PRIMARY KEY NOT NULL,
            entry_id TEXT NOT NULL,
            local_payload TEXT NOT NULL,
            remote_payload TEXT NOT NULL,
            applied_side TEXT NOT NULL,
            created_at REAL NOT NULL,
            resolved_at REAL
        );
        CREATE INDEX IF NOT EXISTS idx_conflicts_open ON conflicts(resolved_at);

        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );

        CREATE VIRTUAL TABLE IF NOT EXISTS entries_fts USING fts5(
            body,
            content='entries',
            content_rowid='rowid',
            tokenize='trigram'
        );

        CREATE TRIGGER IF NOT EXISTS entries_ai AFTER INSERT ON entries BEGIN
            INSERT INTO entries_fts(rowid, body) VALUES (new.rowid, new.body);
        END;
        CREATE TRIGGER IF NOT EXISTS entries_ad AFTER DELETE ON entries BEGIN
            INSERT INTO entries_fts(entries_fts, rowid, body) VALUES('delete', old.rowid, old.body);
        END;
        CREATE TRIGGER IF NOT EXISTS entries_au AFTER UPDATE OF body ON entries BEGIN
            INSERT INTO entries_fts(entries_fts, rowid, body) VALUES('delete', old.rowid, old.body);
            INSERT INTO entries_fts(rowid, body) VALUES (new.rowid, new.body);
        END;
        """;

    public static void Migrate(Db db)
    {
        var version = db.ScalarLong("PRAGMA user_version;");
        if (version >= CurrentVersion) return;
        if (version < 1)
        {
            db.ExecuteScript(V1);
            db.ExecuteScript("PRAGMA user_version = 1;");
        }
    }
}
