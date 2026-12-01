# Versioning and Compatibility

## Numbers

| Thing | Current | Where |
| --- | --- | --- |
| Envelope magic | `UDY1` | every encrypted file |
| KDF id | `1` (Argon2id v19) | envelope byte 4 |
| Record `schema` | `1` | every JSON record |
| Remote root | `UDiary/v1` | WebDAV path |
| Backup `schema` | `1` | `manifest.json` |

## Rules

1. **Readers are liberal.** Unknown JSON fields are ignored; unknown enum
   values are treated as absent; a missing optional field takes its default.
2. **Writers are conservative.** A writer never emits a field it does not
   understand, and never downgrades `schema`.
3. **The envelope is frozen.** Changing the byte layout requires `UDY2` and a
   new magic. A reader that sees an unknown magic reports "newer version"
   instead of guessing.
4. **KDF changes add an id.** New parameters (e.g. Argon2 128 MiB) keep
   `kdf id = 1` if the algorithm is unchanged; the cost lives in the header.
   A new algorithm gets a new id.
5. **Remote layout changes bump the root.** `UDiary/v2` can coexist with v1;
   the app reads v2 when it exists, otherwise v1, and never writes both.
6. **Schema migrations are one-way.** Once a library is written as v2, v1
   clients must refuse to write, not silently drop fields.

## Deprecation

An old schema is supported for at least one minor release after its successor
ships. Removal is announced in CHANGELOG and requires an ADR.

## Test vectors

Every format change must add a vector under `fixtures/`:

- `entries/` — one canonical entry JSON per edge case (empty body, deleted,
  multi-line, CJK, emoji).
- `scenarios/` — ordered sync transcripts: initial upload, two-device edit,
  deletion vs edit, restore from backup.

A vector is a pair of input and expected output plus a short README. Vectors
are language-neutral; each platform runs them in its own test suite.
