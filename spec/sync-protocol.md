# WebDAV Sync Protocol v1

## Remote layout

```
<root>/manifest.json                 plaintext
<root>/meta/kdf.json                 plaintext KDF parameters
<root>/meta/index.enc                encrypted RemoteIndex
<root>/meta/notebooks.enc            encrypted NotebooksWire
<root>/meta/tags.enc                 encrypted TagsWire
<root>/entries/<xx>/<uuid>.enc       one encrypted EntryWire per entry
```

`<root>` defaults to `UDiary/v1` under the WebDAV base URL. `<xx>` is the
first two lowercase hex characters of the entry UUID, which keeps any single
directory below the common 750-entry limit.

Only `manifest.json` and `meta/kdf.json` are readable by the storage provider.
Everything else is an envelope from [crypto.md](crypto.md).

## manifest.json

```json
{
  "schema": 1,
  "library_id": "…",
  "created_at": "…",
  "app": "UDiary"
}
```

- Created on first sync.
- If the remote `library_id` differs from the local one, the client adopts the
  remote ID only when the local library has never synced; otherwise it aborts
  with `libraryMismatch` rather than merging two unrelated libraries.

## Sync pass

1. `MKCOL` the root, `meta`, and `entries` if missing.
2. Read or create `manifest.json`.
3. Read `meta/kdf.json`. If present, its salt MUST equal the local salt;
   otherwise abort with `kdfMismatch`. If absent, upload the local parameters.
4. `GET meta/index.enc`. HTTP 404 means an empty remote.
5. Decrypt and decode the index. Record its ETag and the server `Date`
   header.
6. **Pull**: for every index entry whose `rev` is newer than the local
   `base_rev`, download `entries/xx/uuid.enc`, decrypt, and apply it. Detect
   clock skew with the server date (see below).
7. **Merge metadata**: if `notebooks_rev` / `tags_rev` is newer than the local
   synced revision, download and apply those collections.
8. **Push**: upload every local entry with `dirty = 1` to its path. Upload
   `notebooks.enc` and `tags.enc` when their revisions changed.
9. Write the new index with `If-Match: <etag>` (or `If-None-Match: *` when
   the remote had no index). On `412 Precondition Failed`, re-read the index and
   retry the whole pass, up to 3 attempts.

Each pass has a budget of 300 HTTP requests. If the budget is exhausted, the
pass stops cleanly, marks the outcome `partial`, and the next pass continues
from the new index. This keeps a first sync on a slow connection from running
forever.

## Conflict rule

An edit conflict exists when both sides changed the same entry since the last
common `rev`.

- The winner is the side with the later `updated_at`, after correcting for
  clock skew using the WebDAV server's `Date` header.
- The loser is never discarded. It is written to the local `conflicts` table
  with both payloads, and the entry keeps the winning content.
- The conflict list shows both versions; the user chooses "keep local" or
  "keep cloud". Resolving rewrites the entry, bumps `rev`, and marks it dirty.
- Deletions are tombstones (`deleted: true` in the index, `deleted_at` in the
  entry). A deletion never silently removes the other side's content: if the
  other side edited after the deletion, a conflict is recorded instead.

## Deletion and trash

- Deleting an entry sets `deleted_at`, keeps the row, and uploads a tombstone.
- The trash screen restores within 30 days by clearing `deleted_at`.
- After 30 days the row may be purged locally; the tombstone in the index is
  retained so other devices do not resurrect it.

## Pacing and errors

- Minimum 120 ms between requests.
- `429 Too Many Requests`: wait for `Retry-After` (seconds or HTTP date), then
  retry the request, at most 3 times.
- `5xx`: retry with exponential backoff (0.5 s, 1 s, 2 s) before failing.
- `401` / `403`: stop immediately and report credentials; never loop.
- Network loss: the pass fails, the local database keeps `dirty` flags, and
  the next pass resumes.

## First sync / new device

1. User enters WebDAV settings and the original passphrase (management screen
   or onboarding).
2. `GET meta/kdf.json`; if missing, there is no library to restore.
3. Derive the key with the remote salt and parameters.
4. Run a normal pass. The remote index is the source of truth; local defaults
   ("My Diary") merge by UUID, so no duplicate notebook is created when the
   IDs differ only by name.

## Not in v1

- No background push notifications; sync runs on launch, foreground, background,
  and manual trigger.
- No server-side compaction. Orphan ciphertexts (from failed uploads) are
  harmless and ignored; a future maintenance command may sweep them.
