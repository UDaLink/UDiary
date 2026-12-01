# Architecture

## Shape

```
apps/apple/UDiary            SwiftUI app: navigation, state, design system
apps/apple/Packages/UDiaryCore
  UDiaryDomain               models, wire records, word count, formatting
  UDiaryStorage              SQLite wrapper, schema, DiaryStore
  UDiaryCrypto               Argon2id, envelope, Keychain, CryptoVault
  UDiarySync                 WebDAV client, SyncEngine actor
  UDiaryBackup               ZIP reader/writer, BackupService
spec/                        cross-platform protocol
```

Dependencies point inward: `Sync` and `Backup` depend on `Storage`, `Storage`
on `Domain`, `Crypto` on `Domain`. No UI type leaks into the package, so the
same core can back a macOS app.

The app adds a single `@MainActor @Observable AppModel` that owns the store,
the vault, settings, and the currently displayed lists. Views read from the
model and call intent methods; they never touch SQLite directly except for
read-only queries in search and the editor.

## Local storage

SQLite via a thin wrapper over the system library. One writer connection,
serialized through a lock; reads run on the same queue. This is enough for a
single-user diary and avoids a third-party dependency.

Key tables:

| Table | Purpose |
| --- | --- |
| `notebooks` | id, name, sort_index, timestamps, `deleted_at` |
| `entries` | body, notebook_id, dated_at, rev, base_rev, dirty, device_id, attachments JSON, `deleted_at` |
| `tags` | id, name, `normalized_name` (partial unique index where not deleted) |
| `entry_tags` | many-to-many |
| `drafts` | one row per entry, written on every keystroke |
| `conflicts` | local and remote JSON payloads, applied side, resolved_at |
| `meta` | library_id, device_id, kdf parameters, current notebook, collection revisions |
| `entries_fts` | FTS5 external-content table, `tokenize='trigram'`, maintained by triggers |

Migrations use `PRAGMA user_version` and run inside a transaction. The schema
is created in one script so triggers can use `;` freely.

Search: FTS5 trigram handles substrings down to 3 characters; shorter queries
fall back to `LIKE`. Results are ranked by `bm25` and date.

## Write path

1. Keystroke → `drafts` upsert (synchronous, tiny).
2. Debounce 450 ms → `updateEntry`: body, tags, notebook, `rev += 1`,
   `dirty = 1`, `updated_at = now`.
3. Draft row cleared after the update commits.
4. Closing an empty draft hard-deletes the placeholder entry, so an accidental
   tap on "write" leaves nothing behind.

The editor also flushes on disappear, so backgrounding mid-sentence is safe.

## Sync

`SyncEngine` is an actor. It takes a `WebDAVClient` protocol (HTTP in
production, mock in tests) and a `CryptoVault`.

A pass:

1. Ensure directories, read/create manifest.
2. Compare KDF salt; adopt or create.
3. Read index (encrypted), remember ETag and server date.
4. Pull newer entries, detect conflicts, keep the loser.
5. Merge notebooks/tags by revision.
6. Push dirty entries and changed collections.
7. Write the index with `If-Match`; retry the pass on 412, up to 3 times.

Requests are paced at 120 ms and capped at 300 per pass. The engine reports
progress through a closure; `AppModel` maps it to a status string.

Triggers: app launch, foreground (throttled to once a minute), background,
manual button. A single-flight guard prevents overlapping passes.

## Backup

`BackupService.export` collects notebooks, tags, entries, encodes one
`BackupPayload`, seals it with `CryptoContext.backupPayload`, and writes a ZIP
with a plaintext manifest and the sealed payload.

`import` reverses it inside one SQLite transaction, merging by UUID and
normalized tag name. A wrong passphrase fails before any write.

The ZIP implementation is intentionally minimal: store + deflate read, store
write, CRC-32 verification. No external archive library.

## UI

- `RootView` switches between onboarding, unlock, and the three-tab shell.
- The tab bar is custom: two labels and a raised circular compose button.
- `NotebooksScreen` owns the header, cards, and the notebook panel sheet.
- `EditorScreen` is a full-screen cover with focus on appear, a live word
  count, tag picker, date picker, and notebook picker.
- `ManagementScreen` is a `NavigationStack`; subpages hide the tab bar.
- Theme: warm paper `#F7F4EE`, ink `#1C1B19`, accent `#3F5B54`; serif body at
  17–18 pt, 1.75 line height; dark mode uses warm charcoal, not pure black.

## Testing

- Unit tests (`swift test`): word count, envelope round-trip and tamper
  detection, recovery code, notebook/entry lifecycle, CJK search, tag merge,
  drafts, conflicts, ZIP round-trip, backup export/import, wrong passphrase,
  two-device sync, conflict resolution.
- UI smoke test (`UDiaryUITests`): onboarding → write → close → card → search →
  management → backup → sync → trash, with screenshots attached to the result
  bundle.
- CI runs the package tests on macOS; the UI test is run locally until a
  signing identity is available.

## Deliberate omissions in v1

- No title field, no images. The wire format reserves `attachments`.
- No CloudKit, no vendor backend.
- No background refresh task; sync happens on lifecycle events.
- No key rotation or recovery-code UI yet.
