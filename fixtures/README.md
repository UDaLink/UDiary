# Test Vectors

Language-neutral inputs and expected outputs for the UDiary protocol. Each
platform runs these in its own tests; the iOS reference implementation lives
in `apps/apple/Packages/UDiaryCore/Tests`.

## `entries/`

Canonical `EntryWire` JSON. Used to check snake_case field names, ISO-8601
millisecond timestamps, null handling, Unicode, and attachment placeholders.

| File | What it covers |
| --- | --- |
| `entry-basic.json` | ASCII body, one tag, rev 1 |
| `entry-cjk.json` | Chinese text, multiple tags, backdated |
| `entry-empty.json` | Empty body, no tags |
| `entry-deleted.json` | Tombstone with `deleted_at` |

## `scenarios/`

Ordered sync transcripts. Each step lists the actor, the operation, and the
observable result. These are descriptive, not executable; platforms translate
them into unit tests with a mock WebDAV server.

| File | What it covers |
| --- | --- |
| `two-device-edit.md` | Concurrent edit, newer timestamp wins, loser kept |
| `delete-vs-edit.md` | Deletion collides with an edit, conflict recorded |
| `backup-merge.md` | Import merges by UUID and tag name, never deletes |

## Adding a vector

1. Keep it deterministic: fixed UUIDs, fixed timestamps, fixed cost parameters
   (`m=1024, t=1, p=1` for speed).
2. Do not include real personal data.
3. Update this README and the relevant spec document in the same commit.
