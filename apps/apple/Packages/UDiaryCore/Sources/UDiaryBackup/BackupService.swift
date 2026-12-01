import CryptoKit
import Foundation
import UDiaryCrypto
import UDiaryDomain
import UDiaryStorage

public struct BackupManifest: Codable, Sendable {
    public var schema: Int
    public var app: String
    public var createdAt: Date
    public var entryCount: Int
    public var notebookCount: Int
    public var tagCount: Int
    public var kdf: KDFParameters
    public var payloadFile: String

    public init(
        schema: Int = 1,
        app: String = "UDiary",
        createdAt: Date = Date(),
        entryCount: Int,
        notebookCount: Int,
        tagCount: Int,
        kdf: KDFParameters,
        payloadFile: String = "payload.enc"
    ) {
        self.schema = schema
        self.app = app
        self.createdAt = createdAt
        self.entryCount = entryCount
        self.notebookCount = notebookCount
        self.tagCount = tagCount
        self.kdf = kdf
        self.payloadFile = payloadFile
    }
}

public struct BackupPayload: Codable, Sendable {
    public var schema: Int
    public var exportedAt: Date
    public var libraryId: String
    public var deviceId: String
    public var notebooks: [NotebookWire]
    public var tags: [TagWire]
    public var entries: [EntryWire]

    public init(
        schema: Int = 1,
        exportedAt: Date = Date(),
        libraryId: String,
        deviceId: String,
        notebooks: [NotebookWire],
        tags: [TagWire],
        entries: [EntryWire]
    ) {
        self.schema = schema
        self.exportedAt = exportedAt
        self.libraryId = libraryId
        self.deviceId = deviceId
        self.notebooks = notebooks
        self.tags = tags
        self.entries = entries
    }
}

/// A decrypted backup, exposed so a new device can adopt the backup's library
/// identifier before importing its contents.
public struct BackupInspection: Sendable {
    public let manifest: BackupManifest
    public let payload: BackupPayload

    public init(manifest: BackupManifest, payload: BackupPayload) {
        self.manifest = manifest
        self.payload = payload
    }
}

public enum BackupError: Error, CustomStringConvertible, Sendable {
    case locked
    case missingManifest
    case missingPayload
    case wrongPassphrase
    case unsupportedVersion(Int)

    public var description: String {
        switch self {
        case .locked: return "The library key is locked"
        case .missingManifest: return "The backup has no manifest"
        case .missingPayload: return "The backup has no payload"
        case .wrongPassphrase: return "Wrong passphrase or corrupted backup"
        case let .unsupportedVersion(version): return "Unsupported backup version \(version)"
        }
    }
}

/// `.udiary` = ZIP( manifest.json , payload.enc ).
/// The payload is encrypted with the library key, so the backup password is the diary
/// password. Losing it means losing the backup — the UI says so before exporting.
public final class BackupService: @unchecked Sendable {
    private let store: DiaryStore
    private let vault: CryptoVault

    public init(store: DiaryStore, vault: CryptoVault) {
        self.store = store
        self.vault = vault
    }

    @discardableResult
    public func export(to url: URL) throws -> Int {
        guard vault.isUnlocked, let parameters = vault.parameters else {
            throw BackupError.locked
        }

        let notebooks = try store.allNotebooksForSync().map(NotebookWire.init)
        let tags = try store.allTagsForSync().map(TagWire.init)
        let entries = try store.allEntryRecords().map { EntryWire(entry: $0.entry) }

        let payload = BackupPayload(
            libraryId: store.libraryID,
            deviceId: store.deviceID,
            notebooks: notebooks,
            tags: tags,
            entries: entries
        )
        let plaintext = try UDiaryJSON.encoder().encode(payload)
        let sealed = try Envelope.seal(
            plaintext,
            key: try vault.exportKey(),
            context: CryptoContext.backupPayload,
            parameters: parameters
        )

        let manifest = BackupManifest(
            entryCount: entries.count,
            notebookCount: notebooks.count,
            tagCount: tags.count,
            kdf: parameters
        )
        let manifestData = try UDiaryJSON.encoder(prettyPrinted: true).encode(manifest)

        let archive = Zip.archive([
            ZipEntry(name: "manifest.json", data: manifestData),
            ZipEntry(name: "payload.enc", data: sealed)
        ])
        try archive.write(to: url, options: .atomic)
        return entries.count
    }

    /// Reads and decrypts a backup without touching the store. The caller can then
    /// adopt `payload.libraryId` before merging, which is what first-run restore does.
    public static func inspect(from url: URL, passphrase: String) throws -> BackupInspection {
        let data = try Data(contentsOf: url)
        let entries = try Zip.extract(data)
        guard let manifestData = entries.first(where: { $0.name == "manifest.json" })?.data else {
            throw BackupError.missingManifest
        }
        let manifest = try UDiaryJSON.decoder().decode(BackupManifest.self, from: manifestData)
        guard manifest.schema == 1 else {
            throw BackupError.unsupportedVersion(manifest.schema)
        }
        guard let payloadData = entries.first(where: { $0.name == manifest.payloadFile })?.data else {
            throw BackupError.missingPayload
        }

        let key: SymmetricKey
        do {
            key = try KeyDerivation.key(passphrase: passphrase, parameters: manifest.kdf)
        } catch {
            throw BackupError.wrongPassphrase
        }

        let plaintext: Data
        do {
            plaintext = try Envelope.open(payloadData, key: key, context: CryptoContext.backupPayload)
        } catch {
            throw BackupError.wrongPassphrase
        }

        let payload = try UDiaryJSON.decoder().decode(BackupPayload.self, from: plaintext)
        guard payload.schema == 1 else {
            throw BackupError.unsupportedVersion(payload.schema)
        }
        return BackupInspection(manifest: manifest, payload: payload)
    }

    public func `import`(from url: URL, passphrase: String) throws -> DiaryStore.ImportReport {
        let inspection = try Self.inspect(from: url, passphrase: passphrase)
        return try store.mergeImported(
            notebooks: inspection.payload.notebooks,
            tags: inspection.payload.tags,
            entries: inspection.payload.entries
        )
    }
}

