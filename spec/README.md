# UDiary Protocol Specifications

This directory is the source of truth for anything that crosses a device
boundary: the JSON wire format, the encrypted envelope, the WebDAV layout,
and the sync algorithm. Every platform implements these documents; none of
them owns the format.

| Document | Scope |
| --- | --- |
| [file-format.md](file-format.md) | JSON conventions, records, backup archive |
| [crypto.md](crypto.md) | Argon2id parameters, envelope bytes, AAD contexts |
| [sync-protocol.md](sync-protocol.md) | remote layout, merge rules, retries, limits |
| [versioning.md](versioning.md) | schema numbers and compatibility rules |

Test vectors live in [`../fixtures`](../fixtures). A change to a document here
requires a matching vector and an ADR when it breaks compatibility.

The reference implementation is `apps/apple/Packages/UDiaryCore`; it is
expected to pass all vectors. Where this document and the code disagree, the
document wins and the code is fixed.
