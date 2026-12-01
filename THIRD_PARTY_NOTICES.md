# Third-Party Notices

UDiary's Apple clients ship no third-party runtime package. The Windows client
is self-contained and redistributes the components listed below.

## Argon2 (Apple)

`apps/apple/Packages/UDiaryCore/Sources/CArgon2` vendors the reference
implementation by Daniel Dinu, Dmitry Khovratovich, Jean-Philippe Aumasson,
Samuel Neves, and the PHC winners.

- Upstream: https://github.com/P-H-C/phc-winner-argon2 (tag 20190702)
- License: CC0 1.0 Universal / Apache License 2.0 (dual)
- Files: `argon2.c`, `core.c`, `encoding.c`, `thread.c`, `blake2/blake2b.c`,
  and headers.

The vendor copy is unmodified except for include paths.

## SQLite

Apple clients link the operating system's `libsqlite3`. The Windows client
ships `e_sqlite3` from SQLitePCLRaw.

- Upstream: https://sqlite.org
- License: public domain.

## Apple frameworks

SwiftUI, CryptoKit, Security, LocalAuthentication, UniformTypeIdentifiers, and
SF Symbols are provided by Apple under the Xcode and iOS SDK agreements.

## Windows App SDK / WinUI 3

The Windows client is built with Microsoft Windows App SDK and WinUI 3, and
redistributes the self-contained Windows App SDK runtime with the app.

- Upstream: https://github.com/microsoft/WindowsAppSDK
- Package: `Microsoft.WindowsAppSDK` 1.8.260921001
- License: Microsoft Software License Terms for the Microsoft Windows App SDK
  (the NuGet package's `license.txt`). Redistribution of binplaced runtime
  files with the application is permitted by those terms.

## Microsoft.Windows.SDK.BuildTools

Build-time tooling used to produce the Windows package. Not shipped as a
separate runtime component.

- Package: `Microsoft.Windows.SDK.BuildTools` 10.0.26100.9457
- License: Microsoft Windows SDK license terms
  (https://aka.ms/WinSDKLicenseURL).

## Microsoft.Data.Sqlite

ADO.NET provider used by the Windows client.

- Upstream: https://github.com/dotnet/efcore
- Package: `Microsoft.Data.Sqlite` 9.0.23
- License: MIT.

## SQLitePCLRaw

Native SQLite bindings used by `Microsoft.Data.Sqlite` on Windows.

- Upstream: https://github.com/ericsink/SQLitePCLRaw
- Packages: `SQLitePCLRaw.bundle_e_sqlite3` and `SQLitePCLRaw.core` 2.1.13
- License: Apache License 2.0.

## Konscious.Security.Cryptography.Argon2

Managed Argon2id implementation used by the Windows core.

- Upstream: https://github.com/kmaragon/Konscious.Security.Cryptography
- Package: `Konscious.Security.Cryptography.Argon2` 1.3.1
- License: MIT.

## System.Security.Cryptography.ProtectedData

DPAPI wrapper used to protect the saved WebDAV password on Windows.

- Upstream: https://github.com/dotnet/runtime
- Package: `System.Security.Cryptography.ProtectedData` 8.0.0
- License: MIT.

## Fonts

The apps use the system serif and sans fonts (New York / SF on Apple,
Georgia / Segoe UI on Windows). No font files are bundled.

## Test-only

XCTest and XCUITest ship with Xcode. xUnit ships with the .NET SDK test
template. No mock server library is used; the sync tests implement a small
in-memory `WebDAVClient`.
