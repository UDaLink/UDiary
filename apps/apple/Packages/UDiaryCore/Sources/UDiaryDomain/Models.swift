import Foundation

// MARK: - Identifier

/// A type-safe UUID identifier. `ID<Scope>` prevents mixing up entry IDs and notebook IDs
/// while still encoding as a plain lowercase UUID string on the wire.
public struct ID<Scope>: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public init?(string: String) {
        guard let value = UUID(uuidString: string) else { return nil }
        self.rawValue = value
    }

    public var description: String { rawValue.uuidString.lowercased() }

    /// First two hex characters, used for remote directory sharding.
    public var shard: String { String(description.prefix(2)) }
}

extension ID: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = UUID(uuidString: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid UUID string: \(raw)"
            )
        }
        self.rawValue = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

public enum EntryScope {}
public enum NotebookScope {}
public enum TagScope {}

public typealias EntryID = ID<EntryScope>
public typealias NotebookID = ID<NotebookScope>
public typealias TagID = ID<TagScope>

// MARK: - Entities

public struct Notebook: Identifiable, Equatable, Sendable {
    public var id: NotebookID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var sortIndex: Int
    public var deletedAt: Date?
    /// Server revision this notebook was last synced at. 0 means never synced.
    public var rev: Int

    public init(
        id: NotebookID = NotebookID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sortIndex: Int = 0,
        deletedAt: Date? = nil,
        rev: Int = 0
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sortIndex = sortIndex
        self.deletedAt = deletedAt
        self.rev = rev
    }
}

public struct Tag: Identifiable, Equatable, Sendable {
    public var id: TagID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var rev: Int

    public init(
        id: TagID = TagID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        rev: Int = 0
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.rev = rev
    }
}

public struct Attachment: Codable, Hashable, Sendable {
    public var id: String
    public var kind: String
    public var fileName: String
    public var byteSize: Int
    public var sha256: String

    public init(id: String, kind: String, fileName: String, byteSize: Int, sha256: String) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.byteSize = byteSize
        self.sha256 = sha256
    }
}

public struct DiaryEntry: Identifiable, Equatable, Sendable {
    public var id: EntryID
    public var notebookID: NotebookID
    public var body: String
    /// The date the entry belongs to. Editable by the user; drives list ordering.
    public var datedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var tagIDs: [TagID]
    /// Content revision, incremented on every local edit and on every accepted remote change.
    public var rev: Int
    public var deviceID: String?
    /// Reserved for v1.1 image attachments. Always empty in v1.
    public var attachments: [Attachment]

    public init(
        id: EntryID = EntryID(),
        notebookID: NotebookID,
        body: String = "",
        datedAt: Date = Date(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        tagIDs: [TagID] = [],
        rev: Int = 0,
        deviceID: String? = nil,
        attachments: [Attachment] = []
    ) {
        self.id = id
        self.notebookID = notebookID
        self.body = body
        self.datedAt = datedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.tagIDs = tagIDs
        self.rev = rev
        self.deviceID = deviceID
        self.attachments = attachments
    }

    public var isDeleted: Bool { deletedAt != nil }
}

// MARK: - Derived values

public enum EntryFormatting {
    /// First non-empty line, collapsed whitespace, trimmed to `limit` characters.
    public static func excerpt(from body: String, limit: Int = 140) -> String {
        let firstLine = body
            .split(whereSeparator: \.isNewline)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? ""
        let collapsed = firstLine
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit)) + "…"
    }
}

public enum WordCount {
    /// CJK characters count individually; runs of Latin letters/digits count as one word.
    public static func count(_ text: String) -> Int {
        var total = 0
        var inLatinWord = false

        for scalar in text.unicodeScalars {
            if isCJK(scalar) {
                total += 1
                inLatinWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inLatinWord {
                    total += 1
                    inLatinWord = true
                }
            } else {
                inLatinWord = false
            }
        }
        return total
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF,   // Hiragana + Katakana
             0x3400...0x4DBF,   // CJK Extension A
             0x4E00...0x9FFF,   // CJK Unified Ideographs
             0xAC00...0xD7AF,   // Hangul syllables
             0xF900...0xFAFF:   // CJK Compatibility Ideographs
            return true
        default:
            return false
        }
    }
}
