# 0004 — SQLite as the only source of truth, with a thin in-house wrapper

Status: accepted (2026-11-30)

## Context

The first plan used GRDB for migrations, FTS5, and typed rows. During setup,
`github.com` was unreachable over git and SSH from the build machine, so Swift
Package Manager could not fetch GRDB. The app must build from a clean clone
without a proxy.

## Decision

Use the system SQLite (`libsqlite3`) through a small wrapper:

- `SQLiteDatabase`: open, serialized write transactions, `executeScript`.
- `SQLRow` / `SQLValue`: typed column access without a query builder.
- `Schema`: one v1 script plus `PRAGMA user_version` migrations.
- `DiaryStore`: all queries live here, written as SQL with bound parameters.

No third-party runtime dependency ships in the app.

## Consequences

- Zero supply-chain surface and no network requirement to build.
- We own migration and statement correctness; tests cover the critical paths.
- FTS5 must be compiled into the system SQLite (it is on iOS 17+).
- If the project later adopts GRDB, it can be introduced behind `DiaryStore`
  without touching UI or sync code.
