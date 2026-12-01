# Contributing

Thanks for wanting to help. UDiary is a small, deliberately boring codebase:
native UI, one SQLite file, one encrypted sync format.

## Before you start

- Read [spec/](spec/) if your change touches storage, crypto, sync, or backup.
- Read [docs/architecture.md](docs/architecture.md) for the layering.
- For a format change, open an issue first. It needs a spec edit, fixtures,
  and an ADR before code.

## Setup

```bash
brew install xcodegen
cd apps/apple
xcodegen generate
open UDiary.xcodeproj
```

Core tests do not need the Xcode project:

```bash
cd apps/apple/Packages/UDiaryCore
swift test
```

UI smoke test (simulator, no signing identity needed):

```bash
cd apps/apple
xcodebuild test -project UDiary.xcodeproj -scheme UDiary \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  CODE_SIGNING_ALLOWED=NO
```

## Rules

1. **Never commit generated output.** No `*.xcodeproj`, `DerivedData`,
   `.build`, `oh_modules`, `node_modules`, screenshots, signing material, or
   personal `.udiary` files. `.gitignore` is enforced in review.
2. **Spec first.** A wire-format change updates `spec/` and `fixtures/` in the
   same PR.
3. **One concern per PR.** A feature, a refactor, and a format change are
   three PRs.
4. **Tests.** New storage or sync behavior needs a unit test. UI changes need
   either a UI test or a screenshot in the PR description.
5. **No new runtime dependency** without an ADR. The app currently ships zero
   third-party runtime libraries.
6. **Localization.** User-facing strings go through `localized(_:_:)` and both
   `zh-Hans` and `en` strings files.
7. **Formatting.** 4 spaces, 120-column soft limit, `swiftformat` defaults are
   close enough; do not reformat unrelated code.

## Commit messages

Conventional prefixes, imperative mood:

```
feat(ios): keep the editor open when the app backgrounds
fix(sync): retry index write on 412 instead of failing the pass
docs(spec): clarify tombstone retention
```

Reference an issue when one exists: `fix(sync): … (#42)`.

## Adding a platform

1. Create `apps/<platform>/` with its own build files.
2. Implement `spec/file-format.md`, `spec/crypto.md`, `spec/sync-protocol.md`.
3. Add a runner for `fixtures/` and make it pass.
4. Add a CI job scoped to that directory.
5. Update the README matrix and CHANGELOG.

## Review

- Two approvals for crypto, sync, or backup changes.
- One approval for everything else.
- CI must be green; UI test failures include screenshots, please attach them.

## License

By contributing you agree your work is licensed under the MIT license and that
you have the right to submit it.
