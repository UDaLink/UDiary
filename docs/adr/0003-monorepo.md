# 0003 — One repository for all platforms

Status: accepted (2026-11-30)

## Context

The apps share a protocol, design language, and release cadence. Splitting
them into five repositories would require versioned protocol packages and
cross-repo PRs for every format change.

## Decision

A single monorepo:

```
apps/{apple,harmony,android,windows}
spec/  fixtures/  docs/  design/  scripts/  .github/
```

Platform build outputs, dependencies, signing material, and personal test
data are ignored. `.gitignore` is part of the contract: a clean clone should
contain source, specs, and design assets only.

## Consequences

- One issue tracker, one CI matrix, one changelog.
- Protocol changes and all consumers land in one commit.
- CI must scope jobs by path so an iOS change does not build Android.
- Repository size stays small because build artifacts are never committed.
