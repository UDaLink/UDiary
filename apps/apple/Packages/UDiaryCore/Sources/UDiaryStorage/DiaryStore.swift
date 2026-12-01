import Foundation
import UDiaryDomain

// MARK: - Read models

public struct NotebookSummary: Identifiable, Equatable, Sendable {
    public let notebook: Notebook
    public let entryCount: Int
    public let lastModified: Date

    public var id: NotebookID { notebook.id }
}

public struct EntryRecord: Identifiable, Sendable {
    public var entry: DiaryEntry
    public var dirty: Bool
    public var baseRev: Int
    public var lastSyncedAt: Date?

    public var id: EntryID { entry.id }
}

public enum ConflictSide: String, Sendable {
    case local
    case remote
}

public struct ConflictRecord: Identifiable, Sendable {
    public let id: String
    public let entryID: EntryID
    public let local: EntryWire
    public let remote: EntryWire
    public let applied: ConflictSide
    public let createdAt: Date
    public let resolvedAt: Date?

    public var isOpen: Bool { resolvedAt == nil }
}

// MARK: - Store

/// The single local source of truth. Everything the UI and the sync engine read or write
/// goes through this type. JSON is produced only at the sync/backup boundary.
public final class DiaryStore: @unchecked Sendable {
    public let database: SQLiteDatabase
    public let deviceID: String
    public private(set) var libraryID: String

    private init(database: SQLiteDatabase, deviceID: String, libraryID: String) {
        self.database = database
        self.deviceID = deviceID
        self.libraryID = libraryID
    }

    public static func open(at url: URL) throws -> DiaryStore {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let database = try SQLiteDatabase(path: url.path)
        try Migration.run(on: database)

        let (deviceID, libraryID) = try database.write { executor -> (String, String) in
            let existingDevice = try Self.meta("device_id", in: executor)
            let device = existingDevice ?? UUID().uuidString.lowercased()
            if existingDevice == nil {
                try Self.setMeta("device_id", value: device, in: executor)
            }
            let existingLibrary = try Self.meta("library_id", in: executor)
            let library = existingLibrary ?? UUID().uuidString.lowercased()
            if existingLibrary == nil {
                try Self.setMeta("library_id", value: library, in: executor)
            }
            return (device, library)
        }

        return DiaryStore(database: database, deviceID: deviceID, libraryID: libraryID)
    }

    public static func defaultDatabaseURL() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return support.appendingPathComponent("UDiary", isDirectory: true)
            .appendingPathComponent("udiary.sqlite", isDirectory: false)
    }

    // MARK: - Bootstrap

    @discardableResult
    public func bootstrap(defaultNotebookName: String) throws -> NotebookID {
        let alive = try notebooks()
        if let first = alive.first {
            if currentNotebookID() == nil {
                setCurrentNotebook(first.id)
            }
            return first.id
        }
        let notebook = try createNotebook(name: defaultNotebookName)
        setCurrentNotebook(notebook.id)
        return notebook.id
    }

    public func currentNotebookID() -> NotebookID? {
        guard let raw = try? readMeta("current_notebook_id") else { return nil }
        return NotebookID(string: raw)
    }

    public func setCurrentNotebook(_ id: NotebookID) {
        try? writeMeta("current_notebook_id", id.description)
    }

    // MARK: - Notebooks

    public func notebooks() throws -> [NotebookSummary] {
        try database.read { executor in
            let rows = try executor.rows(
                """
                SELECT n.*,
                    (SELECT COUNT(*) FROM entries e
                     WHERE e.notebook_id = n.id AND e.deleted_at IS NULL) AS entry_count,
                    COALESCE((SELECT MAX(e.updated_at) FROM entries e
                     WHERE e.notebook_id = n.id AND e.deleted_at IS NULL), n.updated_at) AS last_modified
                FROM notebooks n
                WHERE n.deleted_at IS NULL
                ORDER BY n.sort_index ASC, n.created_at ASC;
                """
            )
            return rows.map { row in
                NotebookSummary(
                    notebook: Self.notebook(from: row),
                    entryCount: Int(row.int("entry_count") ?? 0),
                    lastModified: Self.date(row["last_modified"]) ?? Date()
                )
            }
        }
    }

    @discardableResult
    public func createNotebook(name: String) throws -> Notebook {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = Notebook(
            name: trimmed.isEmpty ? "未命名" : trimmed,
            sortIndex: try nextNotebookSortIndex(),
            rev: 1
        )
        try database.write { executor in
            try executor.run(
                """
                INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty)
                VALUES (?, ?, ?, ?, ?, 1, 1);
                """,
                [
                    .text(notebook.id.description),
                    .text(notebook.name),
                    .real(notebook.createdAt.timeIntervalSince1970),
                    .real(notebook.updatedAt.timeIntervalSince1970),
                    .integer(Int64(notebook.sortIndex))
                ]
            )
            try Self.setMeta("notebooks_dirty", value: "1", in: executor)
        }
        return notebook
    }

    public func renameNotebook(_ id: NotebookID, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try database.write { executor in
            try executor.run(
                "UPDATE notebooks SET name = ?, updated_at = ?, dirty = 1 WHERE id = ?;",
                [.text(trimmed), .real(Date().timeIntervalSince1970), .text(id.description)]
            )
            try Self.setMeta("notebooks_dirty", value: "1", in: executor)
        }
    }

    /// Soft-deletes the notebook and every entry inside it. Entries stay recoverable
    /// from the recycle bin for 30 days.
    public func deleteNotebook(_ id: NotebookID) throws {
        try database.write { executor in
            let now = Date().timeIntervalSince1970
            try executor.run(
                "UPDATE notebooks SET deleted_at = ?, updated_at = ?, dirty = 1 WHERE id = ?;",
                [.real(now), .real(now), .text(id.description)]
            )
            try executor.run(
                """
                UPDATE entries SET deleted_at = ?, updated_at = ?, dirty = 1, rev = rev + 1
                WHERE notebook_id = ? AND deleted_at IS NULL;
                """,
                [.real(now), .real(now), .text(id.description)]
            )
            try Self.setMeta("notebooks_dirty", value: "1", in: executor)
        }
        if currentNotebookID() == id {
            if let next = try notebooks().first {
                setCurrentNotebook(next.id)
            }
        }
    }

    public func allNotebooksForSync() throws -> [Notebook] {
        try database.read { executor in
            try executor.rows("SELECT * FROM notebooks ORDER BY created_at ASC;")
                .map(Self.notebook(from:))
        }
    }

    public func notebookRecord(_ id: NotebookID) throws -> Notebook? {
        try database.read { executor in
            try executor.rows("SELECT * FROM notebooks WHERE id = ?;", [.text(id.description)])
                .first
                .map(Self.notebook(from:))
        }
    }

    // MARK: - Entries

    public func entries(in notebookID: NotebookID, limit: Int = 500, offset: Int = 0) throws -> [DiaryEntry] {
        try database.read { executor in
            let rows = try executor.rows(
                """
                SELECT * FROM entries
                WHERE notebook_id = ? AND deleted_at IS NULL
                ORDER BY dated_at DESC, created_at DESC
                LIMIT ? OFFSET ?;
                """,
                [.text(notebookID.description), .integer(Int64(limit)), .integer(Int64(offset))]
            )
            let entries = rows.map(Self.entry(from:))
            return try Self.attachTags(to: entries, executor: executor)
        }
    }

    /// All live entries across every notebook, newest first. Used by the Mac
    /// "All entries" overview and the compact list when no notebook is selected.
    public func allEntries(limit: Int = 1000, offset: Int = 0) throws -> [DiaryEntry] {
        try database.read { executor in
            let rows = try executor.rows(
                """
                SELECT * FROM entries
                WHERE deleted_at IS NULL
                ORDER BY dated_at DESC, created_at DESC
                LIMIT ? OFFSET ?;
                """,
                [.integer(Int64(limit)), .integer(Int64(offset))]
            )
            return try Self.attachTags(to: rows.map(Self.entry(from:)), executor: executor)
        }
    }

    /// Live entries carrying one tag, newest first.
    public func entries(tagged tagID: TagID, limit: Int = 500, offset: Int = 0) throws -> [DiaryEntry] {
        try database.read { executor in
            let rows = try executor.rows(
                """
                SELECT e.* FROM entries e
                JOIN entry_tags et ON et.entry_id = e.id
                WHERE et.tag_id = ? AND e.deleted_at IS NULL
                ORDER BY e.dated_at DESC, e.created_at DESC
                LIMIT ? OFFSET ?;
                """,
                [.text(tagID.description), .integer(Int64(limit)), .integer(Int64(offset))]
            )
            return try Self.attachTags(to: rows.map(Self.entry(from:)), executor: executor)
        }
    }

    public func entry(_ id: EntryID) throws -> DiaryEntry? {
        try database.read { executor in
            let rows = try executor.rows("SELECT * FROM entries WHERE id = ?;", [.text(id.description)])
            guard let row = rows.first else { return nil }
            let entry = Self.entry(from: row)
            return try Self.attachTags(to: [entry], executor: executor).first
        }
    }

    @discardableResult
    public func createEntry(
        in notebookID: NotebookID,
        body: String = "",
        datedAt: Date = Date(),
        tagIDs: [TagID] = []
    ) throws -> DiaryEntry {
        let now = Date()
        let entry = DiaryEntry(
            notebookID: notebookID,
            body: body,
            datedAt: datedAt,
            createdAt: now,
            updatedAt: now,
            tagIDs: tagIDs,
            rev: 1,
            deviceID: deviceID
        )
        try database.write { executor in
            try executor.run(
                """
                INSERT INTO entries
                    (id, notebook_id, body, dated_at, created_at, updated_at, rev, dirty, device_id, attachments)
                VALUES (?, ?, ?, ?, ?, ?, 1, 1, ?, '[]');
                """,
                [
                    .text(entry.id.description),
                    .text(notebookID.description),
                    .text(body),
                    .real(datedAt.timeIntervalSince1970),
                    .real(now.timeIntervalSince1970),
                    .real(now.timeIntervalSince1970),
                    .text(deviceID)
                ]
            )
            try Self.replaceTags(entryID: entry.id, tagIDs: tagIDs, in: executor)
            try Self.touchNotebook(notebookID, at: now, in: executor)
        }
        return entry
    }

    @discardableResult
    public func updateEntry(
        _ id: EntryID,
        body: String? = nil,
        notebookID: NotebookID? = nil,
        datedAt: Date? = nil,
        tagIDs: [TagID]? = nil
    ) throws -> DiaryEntry? {
        let now = Date()
        try database.write { executor in
            guard let row = try executor.rows(
                "SELECT * FROM entries WHERE id = ?;",
                [.text(id.description)]
            ).first else { return }

            let current = Self.entry(from: row)
            let newBody = body ?? current.body
            let newNotebook = notebookID ?? current.notebookID
            let newDate = datedAt ?? current.datedAt

            try executor.run(
                """
                UPDATE entries
                SET body = ?, notebook_id = ?, dated_at = ?, updated_at = ?,
                    rev = rev + 1, dirty = 1
                WHERE id = ?;
                """,
                [
                    .text(newBody),
                    .text(newNotebook.description),
                    .real(newDate.timeIntervalSince1970),
                    .real(now.timeIntervalSince1970),
                    .text(id.description)
                ]
            )
            if let tagIDs {
                try Self.replaceTags(entryID: id, tagIDs: tagIDs, in: executor)
            }
            try Self.touchNotebook(newNotebook, at: now, in: executor)
            if newNotebook != current.notebookID {
                try Self.touchNotebook(current.notebookID, at: now, in: executor)
            }
        }
        return try entry(id)
    }

    public func deleteEntry(_ id: EntryID) throws {
        let now = Date()
        try database.write { executor in
            try executor.run(
                """
                UPDATE entries SET deleted_at = ?, updated_at = ?, dirty = 1, rev = rev + 1
                WHERE id = ?;
                """,
                [.real(now.timeIntervalSince1970), .real(now.timeIntervalSince1970), .text(id.description)]
            )
            if let notebookID = try executor.rows(
                "SELECT notebook_id FROM entries WHERE id = ?;",
                [.text(id.description)]
            ).first?.string("notebook_id") {
                try Self.touchNotebook(NotebookID(string: notebookID) ?? NotebookID(), at: now, in: executor)
            }
        }
    }

    public func restoreEntry(_ id: EntryID) throws {
        let now = Date()
        try database.write { executor in
            guard let row = try executor.rows(
                "SELECT * FROM entries WHERE id = ?;",
                [.text(id.description)]
            ).first else { return }
            let entry = Self.entry(from: row)

            // Restoring an entry whose notebook was deleted must resurrect the notebook.
            try executor.run(
                "UPDATE notebooks SET deleted_at = NULL, updated_at = ?, dirty = 1 WHERE id = ?;",
                [.real(now.timeIntervalSince1970), .text(entry.notebookID.description)]
            )
            try executor.run(
                """
                UPDATE entries SET deleted_at = NULL, updated_at = ?, dirty = 1, rev = rev + 1
                WHERE id = ?;
                """,
                [.real(now.timeIntervalSince1970), .text(id.description)]
            )
            try Self.setMeta("notebooks_dirty", value: "1", in: executor)
        }
    }

    public func deletedEntries(limit: Int = 200) throws -> [DiaryEntry] {
        try database.read { executor in
            let rows = try executor.rows(
                """
                SELECT * FROM entries WHERE deleted_at IS NOT NULL
                ORDER BY deleted_at DESC LIMIT ?;
                """,
                [.integer(Int64(limit))]
            )
            return rows.map(Self.entry(from:))
        }
    }

    /// Hard-deletes entries that have been in the recycle bin for longer than `days`.
    public func hardDeleteEntry(_ id: EntryID) throws {
        try database.write { executor in
            try executor.run("DELETE FROM entries WHERE id = ?;", [.text(id.description)])
        }
    }

    public func purgeTrash(olderThan days: Int = 30) throws {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970
        try database.write { executor in
            try executor.run(
                "DELETE FROM entries WHERE deleted_at IS NOT NULL AND deleted_at < ?;",
                [.real(cutoff)]
            )
        }
    }

    // MARK: - Search

    public func search(_ rawQuery: String, limit: Int = 100) throws -> [DiaryEntry] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }

        return try database.read { executor in
            var found: [EntryID: DiaryEntry] = [:]
            var order: [EntryID] = []

            func append(_ rows: [SQLRow]) {
                for row in rows {
                    let entry = Self.entry(from: row)
                    if found[entry.id] == nil {
                        found[entry.id] = entry
                        order.append(entry.id)
                    }
                }
            }

            if query.count >= 3 {
                let escaped = "\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                append(try executor.rows(
                    """
                    SELECT e.* FROM entries_fts f
                    JOIN entries e ON e.rowid = f.rowid
                    WHERE entries_fts MATCH ? AND e.deleted_at IS NULL
                    ORDER BY e.dated_at DESC LIMIT ?;
                    """,
                    [.text(escaped), .integer(Int64(limit))]
                ))
            } else {
                append(try executor.rows(
                    """
                    SELECT * FROM entries
                    WHERE deleted_at IS NULL AND body LIKE ?
                    ORDER BY dated_at DESC LIMIT ?;
                    """,
                    [.text("%\(query)%"), .integer(Int64(limit))]
                ))
            }

            append(try executor.rows(
                """
                SELECT e.* FROM entries e
                JOIN entry_tags et ON et.entry_id = e.id
                JOIN tags t ON t.id = et.tag_id
                WHERE e.deleted_at IS NULL AND t.deleted_at IS NULL AND t.name LIKE ?
                ORDER BY e.dated_at DESC LIMIT ?;
                """,
                [.text("%\(query)%"), .integer(Int64(limit))]
            ))

            append(try executor.rows(
                """
                SELECT e.* FROM entries e
                JOIN notebooks n ON n.id = e.notebook_id
                WHERE e.deleted_at IS NULL AND n.deleted_at IS NULL AND n.name LIKE ?
                ORDER BY e.dated_at DESC LIMIT ?;
                """,
                [.text("%\(query)%"), .integer(Int64(limit))]
            ))

            let entries = order.compactMap { found[$0] }
            return try Self.attachTags(to: entries, executor: executor)
        }
    }

    // MARK: - Tags

    public func tags() throws -> [Tag] {
        try database.read { executor in
            try executor.rows(
                "SELECT * FROM tags WHERE deleted_at IS NULL ORDER BY name COLLATE NOCASE ASC;"
            ).map(Self.tag(from:))
        }
    }

    public func allTagsForSync() throws -> [Tag] {
        try database.read { executor in
            try executor.rows("SELECT * FROM tags ORDER BY created_at ASC;").map(Self.tag(from:))
        }
    }

    @discardableResult
    public func ensureTag(named rawName: String) throws -> Tag? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let normalized = Self.normalizeTag(name)

        return try database.write { executor -> Tag in
            if let row = try executor.rows(
                "SELECT * FROM tags WHERE normalized_name = ?;",
                [.text(normalized)]
            ).first {
                var tag = Self.tag(from: row)
                if tag.deletedAt != nil {
                    let now = Date()
                    try executor.run(
                        "UPDATE tags SET deleted_at = NULL, name = ?, updated_at = ?, dirty = 1 WHERE id = ?;",
                        [.text(name), .real(now.timeIntervalSince1970), .text(tag.id.description)]
                    )
                    tag.name = name
                    tag.deletedAt = nil
                    tag.updatedAt = now
                }
                try Self.setMeta("tags_dirty", value: "1", in: executor)
                return tag
            }

            let tag = Tag(name: name, rev: 1)
            try executor.run(
                """
                INSERT INTO tags (id, name, normalized_name, created_at, updated_at, rev, dirty)
                VALUES (?, ?, ?, ?, ?, 1, 1);
                """,
                [
                    .text(tag.id.description),
                    .text(tag.name),
                    .text(normalized),
                    .real(tag.createdAt.timeIntervalSince1970),
                    .real(tag.updatedAt.timeIntervalSince1970)
                ]
            )
            try Self.setMeta("tags_dirty", value: "1", in: executor)
            return tag
        }
    }

    public func renameTag(_ id: TagID, to rawName: String) throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        try database.write { executor in
            try executor.run(
                "UPDATE tags SET name = ?, normalized_name = ?, updated_at = ?, dirty = 1 WHERE id = ?;",
                [
                    .text(name),
                    .text(Self.normalizeTag(name)),
                    .real(Date().timeIntervalSince1970),
                    .text(id.description)
                ]
            )
            try Self.setMeta("tags_dirty", value: "1", in: executor)
        }
    }

    public func deleteTag(_ id: TagID) throws {
        try database.write { executor in
            try executor.run(
                "UPDATE tags SET deleted_at = ?, updated_at = ?, dirty = 1 WHERE id = ?;",
                [.real(Date().timeIntervalSince1970), .real(Date().timeIntervalSince1970), .text(id.description)]
            )
            try Self.setMeta("tags_dirty", value: "1", in: executor)
        }
    }

    // MARK: - Drafts (crash safety)

    public func saveDraft(entryID: EntryID, body: String) throws {
        try database.write { executor in
            try executor.run(
                """
                INSERT INTO drafts (entry_id, body, updated_at) VALUES (?, ?, ?)
                ON CONFLICT(entry_id) DO UPDATE SET body = excluded.body, updated_at = excluded.updated_at;
                """,
                [.text(entryID.description), .text(body), .real(Date().timeIntervalSince1970)]
            )
        }
    }

    public func draft(entryID: EntryID) throws -> String? {
        try database.read { executor in
            try executor.rows(
                "SELECT body FROM drafts WHERE entry_id = ?;",
                [.text(entryID.description)]
            ).first?.string("body")
        }
    }

    public func clearDraft(entryID: EntryID) throws {
        try database.write { executor in
            try executor.run("DELETE FROM drafts WHERE entry_id = ?;", [.text(entryID.description)])
        }
    }

    // MARK: - Conflicts

    public func recordConflict(local: EntryWire, remote: EntryWire, applied: ConflictSide) throws {
        try database.write { executor in
            try executor.run(
                """
                INSERT INTO conflicts (id, entry_id, local_payload, remote_payload, applied_side, created_at)
                VALUES (?, ?, ?, ?, ?, ?);
                """,
                [
                    .text(UUID().uuidString.lowercased()),
                    .text(local.id.description),
                    .text(try Self.encodeJSON(local)),
                    .text(try Self.encodeJSON(remote)),
                    .text(applied.rawValue),
                    .real(Date().timeIntervalSince1970)
                ]
            )
        }
    }

    public func openConflicts() throws -> [ConflictRecord] {
        try database.read { executor in
            try executor.rows(
                "SELECT * FROM conflicts WHERE resolved_at IS NULL ORDER BY created_at DESC;"
            ).compactMap(Self.conflict(from:))
        }
    }

    public func resolveConflict(_ id: String, keep side: ConflictSide) throws {
        let decoder = UDiaryJSON.decoder()
        try database.write { executor in
            guard let row = try executor.rows(
                "SELECT * FROM conflicts WHERE id = ? AND resolved_at IS NULL;",
                [.text(id)]
            ).first,
                let localData = row.string("local_payload")?.data(using: .utf8),
                let remoteData = row.string("remote_payload")?.data(using: .utf8)
            else { return }

            let local = try decoder.decode(EntryWire.self, from: localData)
            let remote = try decoder.decode(EntryWire.self, from: remoteData)
            let payload = side == .local ? local : remote

            let now = Date()
            try executor.run(
                """
                UPDATE entries SET body = ?, notebook_id = ?, dated_at = ?, updated_at = ?,
                    deleted_at = ?, dirty = 1, rev = rev + 1
                WHERE id = ?;
                """,
                [
                    .text(payload.body),
                    .text(payload.notebookId.description),
                    .real(payload.datedAt.timeIntervalSince1970),
                    .real(now.timeIntervalSince1970),
                    payload.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                    .text(payload.id.description)
                ]
            )
            try Self.replaceTags(entryID: payload.id, tagIDs: payload.tagIds, in: executor)
            try executor.run(
                "UPDATE conflicts SET resolved_at = ? WHERE id = ?;",
                [.real(now.timeIntervalSince1970), .text(id)]
            )
            try executor.run(
                "DELETE FROM drafts WHERE entry_id = ?;",
                [.text(payload.id.description)]
            )
        }
    }

    // MARK: - Sync bookkeeping

    public func allEntryRecords() throws -> [EntryRecord] {
        try database.read { executor in
            let rows = try executor.rows("SELECT * FROM entries ORDER BY created_at ASC;")
            let entries = try Self.attachTags(to: rows.map(Self.entry(from:)), executor: executor)
            return zip(rows, entries).map { row, entry in
                EntryRecord(
                    entry: entry,
                    dirty: (row.int("dirty") ?? 0) != 0,
                    baseRev: Int(row.int("base_rev") ?? 0),
                    lastSyncedAt: Self.date(row["last_synced_at"])
                )
            }
        }
    }

    public func entryRecord(_ id: EntryID) throws -> EntryRecord? {
        try database.read { executor in
            guard let row = try executor.rows(
                "SELECT * FROM entries WHERE id = ?;",
                [.text(id.description)]
            ).first else { return nil }
            let entry = try Self.attachTags(to: [Self.entry(from: row)], executor: executor).first!
            return EntryRecord(
                entry: entry,
                dirty: (row.int("dirty") ?? 0) != 0,
                baseRev: Int(row.int("base_rev") ?? 0),
                lastSyncedAt: Self.date(row["last_synced_at"])
            )
        }
    }

    public func markEntrySynced(_ id: EntryID, rev: Int) throws {
        try database.write { executor in
            try executor.run(
                """
                UPDATE entries SET rev = ?, base_rev = ?, dirty = 0, last_synced_at = ?
                WHERE id = ?;
                """,
                [
                    .integer(Int64(rev)),
                    .integer(Int64(rev)),
                    .real(Date().timeIntervalSince1970),
                    .text(id.description)
                ]
            )
        }
    }

    /// Clears the dirty flag only if the user has not typed again while the upload was in flight.
    public func markEntrySyncedIfUnchanged(_ id: EntryID, rev: Int, expectedUpdatedAt: Date) throws {
        try database.write { executor in
            try executor.run(
                """
                UPDATE entries SET rev = ?, base_rev = ?, dirty = 0, last_synced_at = ?
                WHERE id = ? AND ABS(updated_at - ?) < 0.001;
                """,
                [
                    .integer(Int64(rev)),
                    .integer(Int64(rev)),
                    .real(Date().timeIntervalSince1970),
                    .text(id.description),
                    .real(expectedUpdatedAt.timeIntervalSince1970)
                ]
            )
        }
    }

    /// Applies a remote entry that won a merge. Local dirty edits are overwritten.
    public func applyRemoteEntry(_ entry: DiaryEntry) throws {
        try database.write { executor in
            try executor.run(
                "INSERT OR IGNORE INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty) VALUES (?, ?, ?, ?, 0, 1, 1);",
                [
                    .text(entry.notebookID.description),
                    .text("恢复的日记本"),
                    .real(entry.createdAt.timeIntervalSince1970),
                    .real(Date().timeIntervalSince1970)
                ]
            )
            try executor.run(
                """
                INSERT INTO entries
                    (id, notebook_id, body, dated_at, created_at, updated_at, deleted_at,
                     rev, base_rev, dirty, device_id, attachments, last_synced_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?)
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
                """,
                [
                    .text(entry.id.description),
                    .text(entry.notebookID.description),
                    .text(entry.body),
                    .real(entry.datedAt.timeIntervalSince1970),
                    .real(entry.createdAt.timeIntervalSince1970),
                    .real(entry.updatedAt.timeIntervalSince1970),
                    entry.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                    .integer(Int64(entry.rev)),
                    .integer(Int64(entry.rev)),
                    .text(entry.deviceID ?? ""),
                    .text((try? Self.encodeJSON(entry.attachments)) ?? "[]"),
                    .real(Date().timeIntervalSince1970)
                ]
            )
            try Self.replaceTags(entryID: entry.id, tagIDs: entry.tagIDs, in: executor)
        }
    }

    public func notebookSyncState() throws -> (revision: Int, dirty: Bool) {
        try database.read { executor in
            let rev = Int(try Self.meta("notebooks_rev", in: executor) ?? "0") ?? 0
            let dirty = (try Self.meta("notebooks_dirty", in: executor) ?? "0") == "1"
            return (rev, dirty)
        }
    }

    public func tagSyncState() throws -> (revision: Int, dirty: Bool) {
        try database.read { executor in
            let rev = Int(try Self.meta("tags_rev", in: executor) ?? "0") ?? 0
            let dirty = (try Self.meta("tags_dirty", in: executor) ?? "0") == "1"
            return (rev, dirty)
        }
    }

    public func markNotebooksSynced(revision: Int, dirty: Bool) throws {
        try database.write { executor in
            try Self.setMeta("notebooks_rev", value: String(revision), in: executor)
            try Self.setMeta("notebooks_dirty", value: dirty ? "1" : "0", in: executor)
        }
    }

    public func markTagsSynced(revision: Int, dirty: Bool) throws {
        try database.write { executor in
            try Self.setMeta("tags_rev", value: String(revision), in: executor)
            try Self.setMeta("tags_dirty", value: dirty ? "1" : "0", in: executor)
        }
    }

    public func hasDirtyNotebooks() throws -> Bool {
        try database.read { executor in
            try executor.scalarInt("SELECT COUNT(*) FROM notebooks WHERE dirty = 1;") > 0
        }
    }

    public func hasDirtyTags() throws -> Bool {
        try database.read { executor in
            try executor.scalarInt("SELECT COUNT(*) FROM tags WHERE dirty = 1;") > 0
        }
    }

    /// The local side won a conflict: keep the body, remember which remote revision it beat,
    /// and make sure the next upload lands strictly above it.
    public func resolveConflictKeepingLocal(_ id: EntryID, remoteRev: Int) throws {
        try database.write { executor in
            try executor.run(
                """
                UPDATE entries SET dirty = 1, base_rev = ?,
                    rev = MAX(rev, ?)
                WHERE id = ?;
                """,
                [
                    .integer(Int64(remoteRev)),
                    .integer(Int64(remoteRev + 1)),
                    .text(id.description)
                ]
            )
        }
    }

    public func applyRemoteNotebooks(_ wire: [NotebookWire]) throws {
        try database.write { executor in
            for item in wire {
                guard let row = try executor.rows(
                    "SELECT * FROM notebooks WHERE id = ?;",
                    [.text(item.id.description)]
                ).first else {
                    try executor.run(
                        """
                        INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, deleted_at, rev, dirty)
                        VALUES (?, ?, ?, ?, ?, ?, 1, 0);
                        """,
                        [
                            .text(item.id.description),
                            .text(item.name),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            .integer(Int64(item.sortIndex)),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null
                        ]
                    )
                    continue
                }
                let local = Self.notebook(from: row)
                let isDirty = (row.int("dirty") ?? 0) != 0
                if isDirty && item.updatedAt <= local.updatedAt { continue }
                try executor.run(
                    """
                    UPDATE notebooks SET name = ?, created_at = ?, updated_at = ?, sort_index = ?,
                        deleted_at = ?, dirty = 0
                    WHERE id = ?;
                    """,
                    [
                        .text(item.name),
                        .real(item.createdAt.timeIntervalSince1970),
                        .real(item.updatedAt.timeIntervalSince1970),
                        .integer(Int64(item.sortIndex)),
                        item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                        .text(item.id.description)
                    ]
                )
            }
        }
    }

    public func applyRemoteTags(_ wire: [TagWire]) throws {
        try database.write { executor in
            for item in wire {
                if let row = try executor.rows(
                    "SELECT * FROM tags WHERE id = ?;",
                    [.text(item.id.description)]
                ).first {
                    let local = Self.tag(from: row)
                    let isDirty = (row.int("dirty") ?? 0) != 0
                    if isDirty && item.updatedAt <= local.updatedAt { continue }
                    try executor.run(
                        """
                        UPDATE tags SET name = ?, normalized_name = ?, created_at = ?, updated_at = ?,
                            deleted_at = ?, dirty = 0
                        WHERE id = ?;
                        """,
                        [
                            .text(item.name),
                            .text(Self.normalizeTag(item.name)),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                            .text(item.id.description)
                        ]
                    )
                } else {
                    try executor.run(
                        """
                        INSERT INTO tags (id, name, normalized_name, created_at, updated_at, deleted_at, rev, dirty)
                        VALUES (?, ?, ?, ?, ?, ?, 1, 0);
                        """,
                        [
                            .text(item.id.description),
                            .text(item.name),
                            .text(Self.normalizeTag(item.name)),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null
                        ]
                    )
                }
            }
        }
    }

    public func libraryMeta(key: String) throws -> String? {
        try readMeta(key)
    }

    /// A fresh device adopting an existing cloud library keeps the remote identifier so
    /// that two independent libraries can never silently share one folder.
    public func adoptLibraryID(_ id: String) throws {
        try writeMeta("library_id", id)
        libraryID = id
    }

    public func contentCount() throws -> Int {
        try database.read { executor in
            Int(try executor.scalarInt("SELECT (SELECT COUNT(*) FROM entries) + (SELECT COUNT(*) FROM notebooks);"))
        }
    }

    public func setLibraryMeta(key: String, value: String) throws {
        try writeMeta(key, value)
    }

    // MARK: - Meta helpers

    private func readMeta(_ key: String) throws -> String? {
        try database.read { executor in
            try Self.meta(key, in: executor)
        }
    }

    private func writeMeta(_ key: String, _ value: String) throws {
        try database.write { executor in
            try Self.setMeta(key, value: value, in: executor)
        }
    }

    static func meta(_ key: String, in executor: SQLiteExecutor) throws -> String? {
        try executor.rows("SELECT value FROM meta WHERE key = ?;", [.text(key)])
            .first?.string("value")
    }

    static func setMeta(_ key: String, value: String, in executor: SQLiteExecutor) throws {
        try executor.run(
            "INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
            [.text(key), .text(value)]
        )
    }

    // MARK: - Row mapping

    static func date(_ value: SQLValue) -> Date? {
        guard let interval = value.double else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    static func notebook(from row: SQLRow) -> Notebook {
        Notebook(
            id: NotebookID(string: row.string("id") ?? "") ?? NotebookID(),
            name: row.string("name") ?? "",
            createdAt: date(row["created_at"]) ?? Date(),
            updatedAt: date(row["updated_at"]) ?? Date(),
            sortIndex: Int(row.int("sort_index") ?? 0),
            deletedAt: date(row["deleted_at"]),
            rev: Int(row.int("rev") ?? 0)
        )
    }

    static func tag(from row: SQLRow) -> Tag {
        Tag(
            id: TagID(string: row.string("id") ?? "") ?? TagID(),
            name: row.string("name") ?? "",
            createdAt: date(row["created_at"]) ?? Date(),
            updatedAt: date(row["updated_at"]) ?? Date(),
            deletedAt: date(row["deleted_at"]),
            rev: Int(row.int("rev") ?? 0)
        )
    }

    static func entry(from row: SQLRow) -> DiaryEntry {
        let attachments: [Attachment]
        if let json = row.string("attachments")?.data(using: .utf8),
           let decoded = try? UDiaryJSON.decoder().decode([Attachment].self, from: json) {
            attachments = decoded
        } else {
            attachments = []
        }
        return DiaryEntry(
            id: EntryID(string: row.string("id") ?? "") ?? EntryID(),
            notebookID: NotebookID(string: row.string("notebook_id") ?? "") ?? NotebookID(),
            body: row.string("body") ?? "",
            datedAt: date(row["dated_at"]) ?? Date(),
            createdAt: date(row["created_at"]) ?? Date(),
            updatedAt: date(row["updated_at"]) ?? Date(),
            deletedAt: date(row["deleted_at"]),
            tagIDs: [],
            rev: Int(row.int("rev") ?? 0),
            deviceID: row.string("device_id"),
            attachments: attachments
        )
    }

    static func attachTags(to entries: [DiaryEntry], executor: SQLiteExecutor) throws -> [DiaryEntry] {
        guard !entries.isEmpty else { return entries }
        let placeholders = Array(repeating: "?", count: entries.count).joined(separator: ",")
        let rows = try executor.rows(
            "SELECT et.entry_id, et.tag_id FROM entry_tags et WHERE et.entry_id IN (\(placeholders));",
            entries.map { .text($0.id.description) }
        )
        var map: [String: [TagID]] = [:]
        for row in rows {
            guard let entryID = row.string("entry_id"),
                  let tagID = row.string("tag_id").flatMap(TagID.init(string:)) else { continue }
            map[entryID, default: []].append(tagID)
        }

        var result: [DiaryEntry] = []
        result.reserveCapacity(entries.count)
        for var entry in entries {
            entry.tagIDs = map[entry.id.description] ?? []
            result.append(entry)
        }
        return result
    }

    static func replaceTags(entryID: EntryID, tagIDs: [TagID], in executor: SQLiteExecutor) throws {
        try executor.run("DELETE FROM entry_tags WHERE entry_id = ?;", [.text(entryID.description)])
        for tagID in Set(tagIDs) {
            try executor.run(
                "INSERT OR IGNORE INTO entry_tags (entry_id, tag_id) VALUES (?, ?);",
                [.text(entryID.description), .text(tagID.description)]
            )
        }
    }

    static func touchNotebook(_ id: NotebookID, at date: Date, in executor: SQLiteExecutor) throws {
        try executor.run(
            "UPDATE notebooks SET updated_at = ? WHERE id = ?;",
            [.real(date.timeIntervalSince1970), .text(id.description)]
        )
    }

    static func normalizedTag(_ name: String) -> String {
        normalizeTag(name)
    }

    static func normalizeTag(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try UDiaryJSON.encoder().encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    static func conflict(from row: SQLRow) -> ConflictRecord? {
        let decoder = UDiaryJSON.decoder()
        guard let id = row.string("id"),
              let entryIDRaw = row.string("entry_id"),
              let entryID = EntryID(string: entryIDRaw),
              let localRaw = row.string("local_payload")?.data(using: .utf8),
              let remoteRaw = row.string("remote_payload")?.data(using: .utf8),
              let local = try? decoder.decode(EntryWire.self, from: localRaw),
              let remote = try? decoder.decode(EntryWire.self, from: remoteRaw),
              let appliedRaw = row.string("applied_side"),
              let applied = ConflictSide(rawValue: appliedRaw)
        else { return nil }

        return ConflictRecord(
            id: id,
            entryID: entryID,
            local: local,
            remote: remote,
            applied: applied,
            createdAt: date(row["created_at"]) ?? Date(),
            resolvedAt: date(row["resolved_at"])
        )
    }

    // MARK: - Import merge

    public struct ImportReport: Sendable {
        public var notebooksAdded = 0
        public var notebooksUpdated = 0
        public var tagsMerged = 0
        public var entriesAdded = 0
        public var entriesUpdated = 0
        public var entriesSkipped = 0
    }

    /// Merge-only import. Nothing is ever deleted; newer content wins by `updatedAt`.
    /// Tags are matched by name so the same label from two devices collapses into one.
    public func mergeImported(
        notebooks: [NotebookWire],
        tags: [TagWire],
        entries: [EntryWire]
    ) throws -> ImportReport {
        try database.write { executor in
            var report = ImportReport()

            for item in notebooks {
                if let row = try executor.rows(
                    "SELECT * FROM notebooks WHERE id = ?;",
                    [.text(item.id.description)]
                ).first {
                    let local = Self.notebook(from: row)
                    guard item.updatedAt > local.updatedAt else { continue }
                    try executor.run(
                        """
                        UPDATE notebooks SET name = ?, created_at = ?, updated_at = ?,
                            sort_index = ?, deleted_at = ?, dirty = 1
                        WHERE id = ?;
                        """,
                        [
                            .text(item.name),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            .integer(Int64(item.sortIndex)),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                            .text(item.id.description)
                        ]
                    )
                    report.notebooksUpdated += 1
                } else {
                    try executor.run(
                        """
                        INSERT INTO notebooks (id, name, created_at, updated_at, sort_index, deleted_at, rev, dirty)
                        VALUES (?, ?, ?, ?, ?, ?, 1, 1);
                        """,
                        [
                            .text(item.id.description),
                            .text(item.name),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            .integer(Int64(item.sortIndex)),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null
                        ]
                    )
                    report.notebooksAdded += 1
                }
            }

            var tagMap: [TagID: TagID] = [:]
            for item in tags {
                if let row = try executor.rows(
                    "SELECT * FROM tags WHERE normalized_name = ? AND deleted_at IS NULL;",
                    [.text(Self.normalizeTag(item.name))]
                ).first {
                    let existing = Self.tag(from: row)
                    tagMap[item.id] = existing.id
                    report.tagsMerged += 1
                    continue
                }

                if let row = try executor.rows(
                    "SELECT * FROM tags WHERE id = ?;",
                    [.text(item.id.description)]
                ).first {
                    let local = Self.tag(from: row)
                    if item.updatedAt > local.updatedAt {
                        try executor.run(
                            """
                            UPDATE tags SET name = ?, normalized_name = ?, updated_at = ?,
                                deleted_at = ?, dirty = 1
                            WHERE id = ?;
                            """,
                            [
                                .text(item.name),
                                .text(Self.normalizeTag(item.name)),
                                .real(item.updatedAt.timeIntervalSince1970),
                                item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                                .text(item.id.description)
                            ]
                        )
                    }
                } else {
                    try executor.run(
                        """
                        INSERT INTO tags (id, name, normalized_name, created_at, updated_at, deleted_at, rev, dirty)
                        VALUES (?, ?, ?, ?, ?, ?, 1, 1);
                        """,
                        [
                            .text(item.id.description),
                            .text(item.name),
                            .text(Self.normalizeTag(item.name)),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null
                        ]
                    )
                }
                tagMap[item.id] = item.id
                report.tagsMerged += 1
            }

            for item in entries {
                let mappedTags = item.tagIds.compactMap { tagMap[$0] }

                if let row = try executor.rows(
                    "SELECT * FROM entries WHERE id = ?;",
                    [.text(item.id.description)]
                ).first {
                    let local = Self.entry(from: row)
                    guard item.updatedAt > local.updatedAt else {
                        report.entriesSkipped += 1
                        continue
                    }
                    try executor.run(
                        """
                        UPDATE entries SET notebook_id = ?, body = ?, dated_at = ?, created_at = ?,
                            updated_at = ?, deleted_at = ?, rev = rev + 1, dirty = 1, attachments = ?
                        WHERE id = ?;
                        """,
                        [
                            .text(item.notebookId.description),
                            .text(item.body),
                            .real(item.datedAt.timeIntervalSince1970),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            item.deletedAt.map { SQLValue.real($0.timeIntervalSince1970) } ?? .null,
                            .text((try? Self.encodeJSON(item.attachments)) ?? "[]"),
                            .text(item.id.description)
                        ]
                    )
                    try Self.replaceTags(entryID: item.id, tagIDs: mappedTags, in: executor)
                    report.entriesUpdated += 1
                } else {
                    guard item.deletedAt == nil else {
                        report.entriesSkipped += 1
                        continue
                    }
                    try executor.run(
                        """
                        INSERT OR IGNORE INTO notebooks (id, name, created_at, updated_at, sort_index, rev, dirty)
                        VALUES (?, ?, ?, ?, 0, 1, 1);
                        """,
                        [
                            .text(item.notebookId.description),
                            .text("导入的日记本"),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970)
                        ]
                    )
                    try executor.run(
                        """
                        INSERT INTO entries
                            (id, notebook_id, body, dated_at, created_at, updated_at, rev, dirty,
                             device_id, attachments)
                        VALUES (?, ?, ?, ?, ?, ?, 1, 1, ?, ?);
                        """,
                        [
                            .text(item.id.description),
                            .text(item.notebookId.description),
                            .text(item.body),
                            .real(item.datedAt.timeIntervalSince1970),
                            .real(item.createdAt.timeIntervalSince1970),
                            .real(item.updatedAt.timeIntervalSince1970),
                            .text(deviceID),
                            .text((try? Self.encodeJSON(item.attachments)) ?? "[]")
                        ]
                    )
                    try Self.replaceTags(entryID: item.id, tagIDs: mappedTags, in: executor)
                    report.entriesAdded += 1
                }
            }

            try Self.setMeta("notebooks_dirty", value: "1", in: executor)
            try Self.setMeta("tags_dirty", value: "1", in: executor)
            return report
        }
    }

    // MARK: - Private helpers

    private func nextNotebookSortIndex() throws -> Int {
        try database.read { executor in
            Int(try executor.scalarInt("SELECT COALESCE(MAX(sort_index), 0) + 1 FROM notebooks;"))
        }
    }
}
