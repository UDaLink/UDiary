# Third-Party Notices

UDiary ships no third-party runtime package. The following code and assets are
included or linked.

## Argon2

`apps/apple/Packages/UDiaryCore/Sources/CArgon2` vendors the reference
implementation by Daniel Dinu, Dmitry Khovratovich, Jean-Philippe Aumasson,
Samuel Neves, and the PHC winners.

- Upstream: https://github.com/P-H-C/phc-winner-argon2 (tag 20190702)
- License: CC0 1.0 Universal / Apache License 2.0 (dual)
- Files: `argon2.c`, `core.c`, `encoding.c`, `thread.c`, `blake2/blake2b.c`,
  and headers.

The vendor copy is unmodified except for include paths.

## SQLite

Linked from the operating system (`libsqlite3`).

- Upstream: https://sqlite.org
- License: public domain.

## Apple frameworks

SwiftUI, CryptoKit, Security, LocalAuthentication, UniformTypeIdentifiers, and
SF Symbols are provided by Apple under the Xcode and iOS SDK agreements.

## Fonts

The app uses the system serif and sans fonts (New York / SF). No font files
are bundled.

## Test-only

XCTest and XCUITest ship with Xcode. No mock server library is used; the sync
tests implement a small in-memory `WebDAVClient`.
