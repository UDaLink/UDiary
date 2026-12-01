// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UDiaryCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "UDiaryDomain", targets: ["UDiaryDomain"]),
        .library(name: "UDiaryStorage", targets: ["UDiaryStorage"]),
        .library(name: "UDiaryCrypto", targets: ["UDiaryCrypto"]),
        .library(name: "UDiarySync", targets: ["UDiarySync"]),
        .library(name: "UDiaryBackup", targets: ["UDiaryBackup"])
    ],
    targets: [
        .target(
            name: "CArgon2",
            path: "Sources/CArgon2",
            publicHeadersPath: "include"
        ),
        .target(
            name: "UDiaryDomain",
            path: "Sources/UDiaryDomain"
        ),
        .target(
            name: "UDiaryStorage",
            dependencies: ["UDiaryDomain"],
            path: "Sources/UDiaryStorage",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "UDiaryCrypto",
            dependencies: ["UDiaryDomain", "CArgon2"],
            path: "Sources/UDiaryCrypto"
        ),
        .target(
            name: "UDiarySync",
            dependencies: ["UDiaryDomain", "UDiaryCrypto", "UDiaryStorage"],
            path: "Sources/UDiarySync"
        ),
        .target(
            name: "UDiaryBackup",
            dependencies: ["UDiaryDomain", "UDiaryCrypto", "UDiaryStorage"],
            path: "Sources/UDiaryBackup"
        ),
        .testTarget(
            name: "UDiaryCoreTests",
            dependencies: ["UDiaryDomain", "UDiaryStorage", "UDiaryCrypto", "UDiarySync", "UDiaryBackup"],
            path: "Tests/UDiaryCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
