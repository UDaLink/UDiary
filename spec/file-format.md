# File Format v1

## Conventions

- Encoding: UTF-8, no BOM.
- JSON: object keys sorted, no insignificant whitespace required.
- Field names: `snake_case`.
- Timestamps: ISO 8601 with milliseconds and timezone, e.g.
  `2026-11-30T21:04:05.123Z`. Always UTC on write.
- Identifiers: lowercase UUID v4 strings (`8-4-4-4-12`).
- Unknown fields MUST be ignored on read and preserved only where noted.
- `schema` is `1` for every record in this version.

## Identifiers

| Type | Meaning |
| --- | --- |
| `library_id` | Random UUID created with the local database; shared by all devices of one library |
| `entry.id` | UUID, stable for the life of the entry |
| `notebook.id` | UUID |
| `tag.id` | UUID |
| `device_id` | Random UUID per installation, regenerated on reinstall |

`library_id` is not derived from the passphrase and reveals nothing.

## Entry

```json
{
  "schema": 1,
  "id": "5f0c2f9e-6a1e-4a0e-9d5e-2f0f4b7c9a11",
  "notebook_id": "0b6a1d2c-3e4f-4a5b-8c9d-0e1f2a3b4c5d",
  "body": "今天开始用予记。",
  "dated_at": "2026-11-30T13:00:00.000Z",
  "created_at": "2026-11-30T13:00:00.000Z",
  "updated_at": "2026-11-30T13:04:05.123Z",
  "deleted_at": null,
  "tag_ids": ["9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d"],
  "rev": 3,
  "device_id": "c1d2e3f4-a5b6-4c7d-8e9f-0a1b2c3d4e5f",
  "attachments": []
}
```

- `body` is plain text. v1 has no title field; the first line is the title in
  the UI. Line endings are `\n`.
- `dated_at` is the diary date the user sees; it may differ from
  `created_at` (backdating).
- `deleted_at` is a tombstone. Non-null means deleted; the record is kept so
  the deletion can propagate.
- `rev` increases by one on every local edit and is used for conflict
  detection, not as a clock.
- `attachments` is reserved. v1 always writes `[]`; readers must keep unknown
  entries intact when rewriting a record.

## Notebook

```json
{
  "id": "0b6a1d2c-3e4f-4a5b-8c9d-0e1f2a3b4c5d",
  "name": "我的日记",
  "created_at": "2026-11-30T12:00:00.000Z",
  "updated_at": "2026-11-30T12:00:00.000Z",
  "sort_index": 0,
  "deleted_at": null
}
```

`sort_index` is a local ordering hint; ties break by `created_at`, then `id`.
Deleting a notebook sets `deleted_at` and tombstones its entries after 30 days.

## Tag

```json
{
  "id": "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d",
  "name": "旅行",
  "created_at": "2026-11-30T12:00:00.000Z",
  "updated_at": "2026-11-30T12:00:00.000Z",
  "deleted_at": null
}
```

Tag names are unique case-insensitively after Unicode NFKC normalization
(`normalized_name`). Merging two libraries merges tags by normalized name,
keeping the older `id`.

## Collection payloads

`meta/notebooks.enc` decrypts to:

```json
{ "schema": 1, "rev": 7, "notebooks": [ /* Notebook */ ] }
```

`meta/tags.enc` decrypts to:

```json
{ "schema": 1, "rev": 9, "tags": [ /* Tag */ ] }
```

`meta/index.enc` decrypts to:

```json
{
  "schema": 1,
  "library_id": "…",
  "generated_at": "2026-11-30T13:05:00.000Z",
  "device_id": "…",
  "notebooks_rev": 7,
  "tags_rev": 9,
  "entries": [
    { "id": "…", "rev": 3, "updated_at": "…", "deleted": false }
  ]
}
```

## Backup archive (`.udiary`)

A ZIP container. v1 writes entries with the *store* method (no compression),
readers must support store and deflate.

```
manifest.json      plaintext, small
payload.enc        Envelope(CryptoContext.backupPayload) of BackupPayload JSON
```

`manifest.json`:

```json
{
  "schema": 1,
  "app": "UDiary",
  "created_at": "2026-11-30T13:10:00.000Z",
  "entry_count": 128,
  "notebook_count": 4,
  "tag_count": 11,
  "kdf": {
    "algorithm": "argon2id",
    "version": 19,
    "memory_kib": 65536,
    "iterations": 3,
    "parallelism": 1,
    "salt": "<base64>"
  },
  "payload_file": "payload.enc"
}
```

`payload.enc` decrypts to `BackupPayload`:

```json
{
  "schema": 1,
  "exported_at": "…",
  "library_id": "…",
  "device_id": "…",
  "notebooks": [],
  "tags": [],
  "entries": []
}
```

The manifest is plaintext so a backup can be identified without the
passphrase; it contains counts and KDF parameters only, never names, tags, or
text.

Import is merge-only: entries match by `id` and the newer `updated_at` wins;
tags merge by normalized name; nothing is deleted. The whole import runs in
one SQLite transaction.
