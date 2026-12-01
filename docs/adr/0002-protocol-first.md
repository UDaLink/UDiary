# 0002 — Protocol first, implementations second

Status: accepted (2026-11-30)

## Context

Five implementations of an encrypted sync format will drift. A format change
made in Swift and copied by hand into Kotlin is a bug waiting for a user with
two devices.

## Decision

`spec/` is the source of truth. It defines:

- the JSON records and their field names;
- the envelope byte layout and AAD contexts;
- the WebDAV tree and sync algorithm;
- version numbers and compatibility rules.

`fixtures/` holds language-neutral vectors. Every platform must pass them
before shipping. When code and spec disagree, the spec wins.

## Consequences

- A format change is a documentation change first, then five code changes.
- The iOS package is the reference implementation, but not the definition.
- Cross-platform tests are deterministic and do not need a live server.
- Slightly more upfront writing; much less cross-platform debugging.
