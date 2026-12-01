import Foundation
import UDiaryCrypto
import UDiaryDomain
import UDiaryStorage

public enum SyncPhase: String, Sendable {
    case preparing
    case downloading
    case uploading
    case indexing
    case finished
}

public struct SyncProgress: Sendable {
    public var phase: SyncPhase
    public var completed: Int
    public var total: Int
    public var message: String?

    public init(phase: SyncPhase, completed: Int = 0, total: Int = 0, message: String? = nil) {
        self.phase = phase
        self.completed = completed
        self.total = total
        self.message = message
    }
}

public struct SyncOutcome: Sendable {
    public var uploaded = 0
    public var downloaded = 0
    public var conflicts = 0
    public var partial = false
    public var remoteWasEmpty = false
    public var startedAt: Date
    public var finishedAt: Date
    public var serverClockOffset: TimeInterval = 0

    public var summary: String {
        let base = "↑\(uploaded) ↓\(downloaded)" + (conflicts > 0 ? " ⚠\(conflicts)" : "")
        return partial ? base + " (partial)" : base
    }
}

public enum SyncError: Error, CustomStringConvertible, Sendable {
    case locked
    case libraryMismatch
    case kdfMismatch
    case tooManyRetries
    case remoteCorrupted(String)

    public var description: String {
        switch self {
        case .locked: return "The encryption key is locked"
        case .libraryMismatch: return "This cloud folder belongs to another UDiary library"
        case .kdfMismatch: return "The cloud library uses a different passphrase"
        case .tooManyRetries: return "The remote index kept changing; try again later"
        case let .remoteCorrupted(reason): return "Remote data is corrupted: \(reason)"
        }
    }
}

/// WebDAV sync engine.
///
/// Protocol summary (see `spec/sync-protocol.md`):
/// - `manifest.json` is plaintext and contains no user content.
/// - `meta/index.enc` lists every entry with its revision and is written with `If-Match`.
/// - `meta/notebooks.enc` and `meta/tags.enc` are small merged collections.
/// - `entries/<shard>/<uuid>.enc` holds one encrypted entry each.
public actor SyncEngine {
    private let store: DiaryStore
    private let client: WebDAVClient
    private let vault: CryptoVault
    private let root: String
    private let maxRequestsPerSync: Int
    private let requestInterval: TimeInterval
    private let progressHandler: (@Sendable (SyncProgress) -> Void)?

    private var lastRequestAt = Date.distantPast
    private var requestsUsed = 0

    public init(
        store: DiaryStore,
        client: WebDAVClient,
        vault: CryptoVault,
        root: String = "UDiary/v1",
        maxRequestsPerSync: Int = 300,
        requestInterval: TimeInterval = 0.12,
        progress: (@Sendable (SyncProgress) -> Void)? = nil
    ) {
        self.store = store
        self.client = client
        self.vault = vault
        self.root = root
        self.maxRequestsPerSync = maxRequestsPerSync
        self.requestInterval = requestInterval
        self.progressHandler = progress
    }

    // MARK: - Public API

    public func checkConnection() async throws {
        try await client.testConnection()
    }

    public func remoteKDFParameters() async throws -> KDFParameters? {
        guard let response = try await call({ try await client.get(self.root + "/meta/kdf.json") }),
              let parameters = try? UDiaryJSON.decoder().decode(KDFParameters.self, from: response.data)
        else { return nil }
        return parameters
    }

    public func sync() async throws -> SyncOutcome {
        guard vault.isUnlocked, let parameters = vault.parameters else {
            throw SyncError.locked
        }

        for attempt in 0..<3 {
            do {
                return try await runOnce(parameters: parameters)
            } catch WebDAVError.preconditionFailed {
                if attempt == 2 { throw SyncError.tooManyRetries }
            }
        }
        throw SyncError.tooManyRetries
    }

    // MARK: - One pass

    private func runOnce(parameters: KDFParameters) async throws -> SyncOutcome {
        var outcome = SyncOutcome(startedAt: Date(), finishedAt: Date())
        requestsUsed = 0
        report(SyncProgress(phase: .preparing))

        try await client.ensureDirectory(root)
        try await client.ensureDirectory(root + "/meta")
        try await client.ensureDirectory(root + "/entries")

        let manifest = try await loadOrCreateManifest()

        if let remote = try await remoteKDFParameters() {
            guard remote.salt == parameters.salt else { throw SyncError.kdfMismatch }
        } else {
            let data = try UDiaryJSON.encoder().encode(parameters)
            _ = try await call { try await self.client.put(data, to: self.root + "/meta/kdf.json", ifMatch: nil) }
        }

        // MARK: Index

        _ = manifest
        let indexResponse = try await call { try await self.client.get(self.root + "/meta/index.enc") }

        var index: RemoteIndex
        var indexETag: String?
        var remoteWasEmpty = false

        if let response = indexResponse {
            let plaintext = try vault.open(response.data, context: CryptoContext.index)
            index = try UDiaryJSON.decoder().decode(RemoteIndex.self, from: plaintext)
            indexETag = response.etag
            if let serverDate = response.serverDate {
                outcome.serverClockOffset = serverDate.timeIntervalSinceNow
            }
            guard index.libraryId == store.libraryID else {
                throw SyncError.libraryMismatch
            }
        } else {
            index = RemoteIndex(
                libraryId: store.libraryID,
                deviceId: store.deviceID,
                notebooksRev: 0,
                tagsRev: 0,
                entries: []
            )
            indexETag = nil
            remoteWasEmpty = true
        }
        outcome.remoteWasEmpty = remoteWasEmpty

        // MARK: Collections

        index = try await mergeNotebooks(index: index)
        index = try await mergeTags(index: index)

        // MARK: Entries

        let localRecords = try store.allEntryRecords()
        let localMap = Dictionary(uniqueKeysWithValues: localRecords.map { ($0.entry.id, $0) })
        let remoteMap = index.entryIndex()
        var indexMap = remoteMap

        var downloads: [IndexEntry] = []
        var uploads: [EntryRecord] = []
        var conflicts: [(EntryRecord, IndexEntry)] = []

        for record in localRecords {
            if let remote = remoteMap[record.entry.id] {
                if record.dirty {
                    if remote.rev > record.baseRev {
                        conflicts.append((record, remote))
                    } else {
                        uploads.append(record)
                    }
                } else if remote.rev > record.baseRev {
                    downloads.append(remote)
                } else if remote.rev < record.baseRev {
                    uploads.append(record)
                }
            } else {
                uploads.append(record)
            }
        }
        for (id, remote) in remoteMap where localMap[id] == nil && !remote.deleted {
            downloads.append(remote)
        }

        // Downloads first: they may create entries referenced by conflicts later.
        for (offset, remote) in downloads.enumerated() {
            guard requestsUsed < maxRequestsPerSync else {
                outcome.partial = true
                break
            }
            guard let payload = try await fetchEntry(remote.id) else { continue }
            try store.applyRemoteEntry(payload.entry)
            indexMap[remote.id] = IndexEntry(
                id: payload.id,
                rev: payload.rev,
                updatedAt: payload.updatedAt,
                deleted: payload.deletedAt != nil
            )
            outcome.downloaded += 1
            if offset % 10 == 0 {
                report(SyncProgress(phase: .downloading, completed: outcome.downloaded, total: downloads.count))
            }
        }

        // Conflicts: keep both versions locally, then let the later edit win.
        for (record, remoteRef) in conflicts {
            guard requestsUsed < maxRequestsPerSync else {
                outcome.partial = true
                break
            }
            guard let remote = try await fetchEntry(remoteRef.id) else { continue }

            let winner = decide(local: record.entry, remote: remote.entry, offset: outcome.serverClockOffset)
            try store.recordConflict(
                local: EntryWire(entry: record.entry),
                remote: remote,
                applied: winner
            )
            outcome.conflicts += 1

            if winner == .remote {
                try store.applyRemoteEntry(remote.entry)
                indexMap[remote.id] = IndexEntry(
                    id: remote.id,
                    rev: remote.rev,
                    updatedAt: remote.updatedAt,
                    deleted: remote.deletedAt != nil
                )
            } else {
                try store.resolveConflictKeepingLocal(record.entry.id, remoteRev: remote.rev)
                if let updated = try store.entryRecord(record.entry.id) {
                    uploads.append(updated)
                }
            }
        }

        // Uploads.
        var ensuredShards: Set<String> = []
        for (offset, record) in uploads.enumerated() {
            guard requestsUsed < maxRequestsPerSync else {
                outcome.partial = true
                break
            }
            let remoteRev = indexMap[record.entry.id]?.rev ?? 0
            let rev = max(record.entry.rev, remoteRev + 1)

            var entry = record.entry
            entry.rev = rev
            entry.deviceID = store.deviceID

            let plaintext = try UDiaryJSON.encoder().encode(EntryWire(entry: entry))
            let sealed = try vault.seal(plaintext, context: CryptoContext.entry(entry.id))

            let shard = entry.id.shard
            if ensuredShards.insert(shard).inserted {
                _ = try await call {
                    try await self.client.ensureDirectory(self.root + "/entries/" + shard)
                }
            }

            _ = try await call {
                try await self.client.put(sealed, to: self.entryPath(entry.id), ifMatch: nil)
            }
            try store.markEntrySyncedIfUnchanged(entry.id, rev: rev, expectedUpdatedAt: record.entry.updatedAt)

            indexMap[entry.id] = IndexEntry(
                id: entry.id,
                rev: rev,
                updatedAt: entry.updatedAt,
                deleted: entry.deletedAt != nil
            )
            outcome.uploaded += 1
            if offset % 10 == 0 {
                report(SyncProgress(phase: .uploading, completed: outcome.uploaded, total: uploads.count))
            }
        }

        // MARK: Index write

        report(SyncProgress(phase: .indexing))
        index.entries = indexMap.values.sorted { $0.id.description < $1.id.description }
        index.generatedAt = Date()
        index.deviceId = store.deviceID

        let indexPlaintext = try UDiaryJSON.encoder().encode(index)
        let sealedIndex = try vault.seal(indexPlaintext, context: CryptoContext.index)
        _ = try await call {
            try await self.client.put(sealedIndex, to: self.root + "/meta/index.enc", ifMatch: indexETag)
        }

        outcome.finishedAt = Date()
        report(SyncProgress(phase: .finished, message: outcome.summary))
        return outcome
    }

    // MARK: - Collections

    private func mergeNotebooks(index: RemoteIndex) async throws -> RemoteIndex {
        var index = index
        var state = try store.notebookSyncState()

        if index.notebooksRev > state.revision, index.notebooksRev > 0 {
            if let response = try await call({ try await client.get(self.root + "/meta/notebooks.enc") }) {
                let plaintext = try vault.open(response.data, context: CryptoContext.notebooks)
                let payload = try UDiaryJSON.decoder().decode(NotebooksWire.self, from: plaintext)
                try store.applyRemoteNotebooks(payload.notebooks)
                try store.markNotebooksSynced(revision: payload.rev, dirty: false)
                index.notebooksRev = max(index.notebooksRev, payload.rev)
                state = try store.notebookSyncState()
            }
        }

        if try store.hasDirtyNotebooks() {
            let rev = max(index.notebooksRev, state.revision) + 1
            let notebooks = try store.allNotebooksForSync().map(NotebookWire.init)
            let payload = NotebooksWire(rev: rev, deviceId: store.deviceID, notebooks: notebooks)
            let plaintext = try UDiaryJSON.encoder().encode(payload)
            let sealed = try vault.seal(plaintext, context: CryptoContext.notebooks)
            _ = try await call {
                try await self.client.put(sealed, to: self.root + "/meta/notebooks.enc", ifMatch: nil)
            }
            try store.markNotebooksSynced(revision: rev, dirty: false)
            index.notebooksRev = rev
        }
        return index
    }

    private func mergeTags(index: RemoteIndex) async throws -> RemoteIndex {
        var index = index
        var state = try store.tagSyncState()

        if index.tagsRev > state.revision, index.tagsRev > 0 {
            if let response = try await call({ try await client.get(self.root + "/meta/tags.enc") }) {
                let plaintext = try vault.open(response.data, context: CryptoContext.tags)
                let payload = try UDiaryJSON.decoder().decode(TagsWire.self, from: plaintext)
                try store.applyRemoteTags(payload.tags)
                try store.markTagsSynced(revision: payload.rev, dirty: false)
                index.tagsRev = max(index.tagsRev, payload.rev)
                state = try store.tagSyncState()
            }
        }

        if try store.hasDirtyTags() {
            let rev = max(index.tagsRev, state.revision) + 1
            let tags = try store.allTagsForSync().map(TagWire.init)
            let payload = TagsWire(rev: rev, deviceId: store.deviceID, tags: tags)
            let plaintext = try UDiaryJSON.encoder().encode(payload)
            let sealed = try vault.seal(plaintext, context: CryptoContext.tags)
            _ = try await call {
                try await self.client.put(sealed, to: self.root + "/meta/tags.enc", ifMatch: nil)
            }
            try store.markTagsSynced(revision: rev, dirty: false)
            index.tagsRev = rev
        }
        return index
    }

    // MARK: - Remote helpers

    private func loadOrCreateManifest() async throws -> RemoteManifest {
        let path = root + "/manifest.json"
        if let response = try await call({ try await self.client.get(path) }) {
            guard let manifest = try? UDiaryJSON.decoder().decode(RemoteManifest.self, from: response.data) else {
                throw SyncError.remoteCorrupted("manifest.json")
            }
            if manifest.libraryId != store.libraryID {
                guard try store.contentCount() <= 1 else {
                    throw SyncError.libraryMismatch
                }
                try store.adoptLibraryID(manifest.libraryId)
            }
            return manifest
        }

        let manifest = RemoteManifest(libraryId: store.libraryID)
        let data = try UDiaryJSON.encoder().encode(manifest)
        _ = try await call { try await self.client.put(data, to: path, ifMatch: nil) }
        return manifest
    }

    private func fetchEntry(_ id: EntryID) async throws -> EntryWire? {
        guard let response = try await call({ try await self.client.get(self.entryPath(id)) }) else {
            return nil
        }
        let plaintext = try vault.open(response.data, context: CryptoContext.entry(id))
        return try UDiaryJSON.decoder().decode(EntryWire.self, from: plaintext)
    }

    private func entryPath(_ id: EntryID) -> String {
        "\(root)/entries/\(id.shard)/\(id.description).enc"
    }

    // MARK: - Conflict policy

    private func decide(local: DiaryEntry, remote: DiaryEntry, offset: TimeInterval) -> ConflictSide {
        let localTime = local.updatedAt.addingTimeInterval(offset)
        let remoteTime = remote.updatedAt
        if localTime > remoteTime { return .local }
        if remoteTime > localTime { return .remote }
        return (local.deviceID ?? "") > (remote.deviceID ?? "") ? .local : .remote
    }

    // MARK: - Plumbing

    private func noop(_ value: Any) {}

    private func report(_ progress: SyncProgress) {
        progressHandler?(progress)
    }

    /// Counts every request against the per-sync budget and spaces them out so a large
    /// first sync cannot exhaust the 600 requests / 30 minutes WebDAV quota.
    private func call<T>(_ body: () async throws -> T) async throws -> T {
        requestsUsed += 1
        let now = Date()
        let elapsed = now.timeIntervalSince(lastRequestAt)
        if elapsed < requestInterval {
            try? await Task.sleep(nanoseconds: UInt64((requestInterval - elapsed) * 1_000_000_000))
        }
        lastRequestAt = Date()
        return try await body()
    }
}
