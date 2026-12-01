import Foundation

/// Deterministic JSON configuration shared by every on-disk and on-wire payload.
/// Keys are snake_case, dates are ISO-8601 with milliseconds, keys are sorted so that
/// fixtures and hashes stay stable.
public enum UDiaryJSON {
    public static func encoder(prettyPrinted: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = prettyPrinted ? [.sortedKeys, .prettyPrinted] : [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.iso8601.string(from: date))
        }
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = Self.iso8601.date(from: raw) ?? Self.iso8601NoFraction.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(raw)"
            )
        }
        return decoder
    }

    public static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    public static let iso8601NoFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}

// MARK: - Wire payloads

/// One diary entry as stored in the cloud: `entries/<shard>/<uuid>.json` before encryption.
public struct EntryWire: Codable, Equatable, Sendable {
    public var schema: Int
    public var id: EntryID
    public var notebookId: NotebookID
    public var body: String
    public var datedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var tagIds: [TagID]
    public var rev: Int
    public var deviceId: String
    public var attachments: [Attachment]

    public init(schema: Int = 1, entry: DiaryEntry) {
        self.schema = schema
        self.id = entry.id
        self.notebookId = entry.notebookID
        self.body = entry.body
        self.datedAt = entry.datedAt
        self.createdAt = entry.createdAt
        self.updatedAt = entry.updatedAt
        self.deletedAt = entry.deletedAt
        self.tagIds = entry.tagIDs
        self.rev = entry.rev
        self.deviceId = entry.deviceID ?? ""
        self.attachments = entry.attachments
    }

    public var entry: DiaryEntry {
        DiaryEntry(
            id: id,
            notebookID: notebookId,
            body: body,
            datedAt: datedAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            tagIDs: tagIds,
            rev: rev,
            deviceID: deviceId.isEmpty ? nil : deviceId,
            attachments: attachments
        )
    }
}

public struct NotebookWire: Codable, Equatable, Sendable {
    public var id: NotebookID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var sortIndex: Int
    public var deletedAt: Date?

    public init(notebook: Notebook) {
        self.id = notebook.id
        self.name = notebook.name
        self.createdAt = notebook.createdAt
        self.updatedAt = notebook.updatedAt
        self.sortIndex = notebook.sortIndex
        self.deletedAt = notebook.deletedAt
    }

    public var notebook: Notebook {
        Notebook(
            id: id,
            name: name,
            createdAt: createdAt,
            updatedAt: updatedAt,
            sortIndex: sortIndex,
            deletedAt: deletedAt,
            rev: 0
        )
    }
}

public struct TagWire: Codable, Equatable, Sendable {
    public var id: TagID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(tag: Tag) {
        self.id = tag.id
        self.name = tag.name
        self.createdAt = tag.createdAt
        self.updatedAt = tag.updatedAt
        self.deletedAt = tag.deletedAt
    }

    public var tag: Tag {
        Tag(id: id, name: name, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt)
    }
}

/// `meta/notebooks.enc` payload.
public struct NotebooksWire: Codable, Equatable, Sendable {
    public var schema: Int
    public var rev: Int
    public var deviceId: String
    public var notebooks: [NotebookWire]

    public init(schema: Int = 1, rev: Int, deviceId: String, notebooks: [NotebookWire]) {
        self.schema = schema
        self.rev = rev
        self.deviceId = deviceId
        self.notebooks = notebooks
    }
}

/// `meta/tags.enc` payload.
public struct TagsWire: Codable, Equatable, Sendable {
    public var schema: Int
    public var rev: Int
    public var deviceId: String
    public var tags: [TagWire]

    public init(schema: Int = 1, rev: Int, deviceId: String, tags: [TagWire]) {
        self.schema = schema
        self.rev = rev
        self.deviceId = deviceId
        self.tags = tags
    }
}

/// One row of the remote index. The index is what makes sync O(changes) instead of
/// crawling 256 shard directories over WebDAV.
public struct IndexEntry: Codable, Equatable, Sendable {
    public var id: EntryID
    public var rev: Int
    public var updatedAt: Date
    public var deleted: Bool

    public init(id: EntryID, rev: Int, updatedAt: Date, deleted: Bool) {
        self.id = id
        self.rev = rev
        self.updatedAt = updatedAt
        self.deleted = deleted
    }
}

/// `meta/index.enc` payload. Authenticated by the encrypted envelope's AAD.
public struct RemoteIndex: Codable, Equatable, Sendable {
    public var schema: Int
    public var libraryId: String
    public var generatedAt: Date
    public var deviceId: String
    public var notebooksRev: Int
    public var tagsRev: Int
    public var entries: [IndexEntry]

    public init(
        schema: Int = 1,
        libraryId: String,
        generatedAt: Date = Date(),
        deviceId: String,
        notebooksRev: Int,
        tagsRev: Int,
        entries: [IndexEntry]
    ) {
        self.schema = schema
        self.libraryId = libraryId
        self.generatedAt = generatedAt
        self.deviceId = deviceId
        self.notebooksRev = notebooksRev
        self.tagsRev = tagsRev
        self.entries = entries
    }

    public func entryIndex() -> [EntryID: IndexEntry] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }
}

/// `manifest.json`, intentionally plaintext and free of user content.
public struct RemoteManifest: Codable, Equatable, Sendable {
    public var schema: Int
    public var libraryId: String
    public var createdAt: Date
    public var app: String

    public init(schema: Int = 1, libraryId: String, createdAt: Date = Date(), app: String = "UDiary") {
        self.schema = schema
        self.libraryId = libraryId
        self.createdAt = createdAt
        self.app = app
    }
}
