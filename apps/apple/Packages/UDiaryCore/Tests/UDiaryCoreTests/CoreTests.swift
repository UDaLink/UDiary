import CryptoKit
import XCTest
@testable import UDiaryBackup
@testable import UDiaryCrypto
@testable import UDiaryDomain
@testable import UDiaryStorage
@testable import UDiarySync

final class CoreTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for url in temporaryDirectories {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryDirectories = []
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeStore() throws -> DiaryStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("udiary-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return try DiaryStore.open(at: directory.appendingPathComponent("test.sqlite"))
    }

    private func makeVault(libraryID: String, passphrase: String = "correct horse battery staple") throws -> (CryptoVault, KDFParameters) {
        let parameters = KDFParameters(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
            salt: Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        )
        let vault = CryptoVault(libraryID: libraryID)
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        return (vault, parameters)
    }

    // MARK: - Domain

    func testWordCount() {
        XCTAssertEqual(WordCount.count("今天天气很好"), 6)
        XCTAssertEqual(WordCount.count("hello world"), 2)
        XCTAssertEqual(WordCount.count("今天 hello 2026"), 4)
        XCTAssertEqual(WordCount.count(""), 0)
    }

    // MARK: - Crypto

    func testEnvelopeRoundTrip() throws {
        let parameters = KDFParameters(memoryKiB: 1024, iterations: 1, parallelism: 1, salt: Data(repeating: 3, count: 16))
        let key = try KeyDerivation.key(passphrase: "passphrase", parameters: parameters)
        let plaintext = Data("日记内容".utf8)
        let sealed = try Envelope.seal(plaintext, key: key, context: "entry:test", parameters: parameters)

        XCTAssertEqual(try Envelope.open(sealed, key: key, context: "entry:test"), plaintext)
        XCTAssertThrowsError(try Envelope.open(sealed, key: key, context: "entry:other"))
        XCTAssertEqual(try Envelope.parameters(of: sealed).salt, parameters.salt)
    }

    func testEnvelopeDetectsTampering() throws {
        let parameters = KDFParameters(memoryKiB: 1024, iterations: 1, parallelism: 1, salt: Data(repeating: 9, count: 16))
        let key = try KeyDerivation.key(passphrase: "passphrase", parameters: parameters)
        var sealed = try Envelope.seal(Data("secret".utf8), key: key, context: "ctx", parameters: parameters)
        sealed[sealed.count - 1] ^= 0xFF
        XCTAssertThrowsError(try Envelope.open(sealed, key: key, context: "ctx"))
    }

    func testPassphraseCheckRejectsWrongPassphrase() throws {
        let (vault, parameters) = try makeVault(libraryID: "library-a")
        let check = try vault.makePassphraseCheck()
        XCTAssertTrue(vault.verifyPassphraseCheck(check))

        let wrong = CryptoVault(libraryID: "library-a")
        try wrong.unlock(passphrase: "not the passphrase", parameters: parameters)
        XCTAssertFalse(wrong.verifyPassphraseCheck(check))
    }

    func testRecoveryCodeFormat() {
        let code = RecoveryCode.generate()
        let parts = code.split(separator: "-")
        XCTAssertEqual(parts.count, 5)
        XCTAssertTrue(parts.allSatisfy { $0.count == 4 })
    }

    // MARK: - Storage

    func testNotebookAndEntryLifecycle() throws {
        let store = try makeStore()
        let notebookID = try store.bootstrap(defaultNotebookName: "我的日记")
        XCTAssertEqual(try store.notebooks().count, 1)

        let entry = try store.createEntry(in: notebookID, body: "今天去了公园，天气很好。")
        XCTAssertEqual(try store.entries(in: notebookID).count, 1)

        try store.updateEntry(entry.id, body: "今天去了公园，天气很好，还拍了照。")
        let updated = try store.entry(entry.id)
        XCTAssertEqual(updated?.rev, 2)
        XCTAssertTrue(updated?.body.contains("拍了照") ?? false)

        try store.deleteEntry(entry.id)
        XCTAssertEqual(try store.entries(in: notebookID).count, 0)
        XCTAssertEqual(try store.deletedEntries().count, 1)

        try store.restoreEntry(entry.id)
        XCTAssertEqual(try store.entries(in: notebookID).count, 1)
    }

    func testSearchFindsChineseText() throws {
        let store = try makeStore()
        let notebookID = try store.bootstrap(defaultNotebookName: "我的日记")
        _ = try store.createEntry(in: notebookID, body: "今天天气很好，去爬山了。")
        _ = try store.createEntry(in: notebookID, body: "读完了一本小说。")

        XCTAssertEqual(try store.search("爬山").count, 1)
        XCTAssertEqual(try store.search("今天天气").count, 1)
        XCTAssertEqual(try store.search("不存在的词").count, 0)
    }

    func testTagMergeAndRename() throws {
        let store = try makeStore()
        let notebookID = try store.bootstrap(defaultNotebookName: "我的日记")
        let tag = try store.ensureTag(named: "旅行")
        let duplicate = try store.ensureTag(named: "旅行")
        XCTAssertEqual(tag?.id, duplicate?.id)

        let entry = try store.createEntry(in: notebookID, body: "京都", tagIDs: [tag!.id])
        try store.renameTag(tag!.id, to: "出行")
        XCTAssertEqual(try store.tags().first?.name, "出行")
        XCTAssertEqual(try store.entry(entry.id)?.tagIDs, [tag!.id])

        try store.deleteTag(tag!.id)
        XCTAssertTrue(try store.tags().isEmpty)
    }

    func testAllEntriesAndTagFilterKeepTags() throws {
        let store = try makeStore()
        let first = try store.createNotebook(name: "第一本")
        let second = try store.createNotebook(name: "第二本")
        let tag = try XCTUnwrap(store.ensureTag(named: "灵感"))
        let tagged = try store.createEntry(in: first.id, body: "带标签", tagIDs: [tag.id])
        _ = try store.createEntry(in: second.id, body: "另一本", datedAt: Date().addingTimeInterval(-60))

        let all = try store.allEntries()
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.first?.id, tagged.id)

        let filtered = try store.entries(tagged: tag.id)
        XCTAssertEqual(filtered.map(\.id), [tagged.id])
        XCTAssertEqual(filtered.first?.tagIDs, [tag.id])
    }

    func testDraftSurvivesUntilCleared() throws {
        let store = try makeStore()
        let notebookID = try store.bootstrap(defaultNotebookName: "我的日记")
        let entry = try store.createEntry(in: notebookID, body: "")
        try store.saveDraft(entryID: entry.id, body: "写了一半")
        XCTAssertEqual(try store.draft(entryID: entry.id), "写了一半")
        try store.clearDraft(entryID: entry.id)
        XCTAssertNil(try store.draft(entryID: entry.id))
    }

    func testConflictRecordAndResolve() throws {
        let store = try makeStore()
        let notebookID = try store.bootstrap(defaultNotebookName: "我的日记")
        let entry = try store.createEntry(in: notebookID, body: "本地版本")

        let local = EntryWire(entry: entry)
        var remoteEntry = entry
        remoteEntry.body = "云端版本"
        remoteEntry.rev = 5
        remoteEntry.updatedAt = Date().addingTimeInterval(10)
        let remote = EntryWire(entry: remoteEntry)

        try store.recordConflict(local: local, remote: remote, applied: .remote)
        XCTAssertEqual(try store.openConflicts().count, 1)

        let conflict = try store.openConflicts()[0]
        try store.resolveConflict(conflict.id, keep: .local)
        XCTAssertTrue(try store.openConflicts().isEmpty)
        XCTAssertEqual(try store.entry(entry.id)?.body, "本地版本")
    }

    func testBackupInspectionExposesLibraryAndPayload() throws {
        let source = try makeStore()
        let notebookID = try source.bootstrap(defaultNotebookName: "我的日记")
        _ = try source.createEntry(in: notebookID, body: "可恢复的日记")
        let (vault, _) = try makeVault(libraryID: source.libraryID)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inspect-\(UUID().uuidString).udiary")
        try BackupService(store: source, vault: vault).export(to: url)

        let inspection = try BackupService.inspect(from: url, passphrase: "correct horse battery staple")
        XCTAssertEqual(inspection.payload.libraryId, source.libraryID)
        XCTAssertEqual(inspection.manifest.entryCount, 1)
        XCTAssertEqual(inspection.payload.entries.count, 1)
        XCTAssertThrowsError(try BackupService.inspect(from: url, passphrase: "wrong"))
    }

    // MARK: - ZIP

    func testZipRoundTrip() throws {
        let entries = [
            ZipEntry(name: "manifest.json", data: Data("{}".utf8)),
            ZipEntry(name: "payload.enc", data: Data(repeating: 7, count: 4096))
        ]
        let archive = Zip.archive(entries)
        let extracted = try Zip.extract(archive)
        XCTAssertEqual(extracted.count, 2)
        XCTAssertEqual(extracted[1].data, entries[1].data)
    }

    func testZipRejectsCorruption() throws {
        var archive = Zip.archive([ZipEntry(name: "a.txt", data: Data("hello".utf8))])
        archive[archive.count - 30] ^= 0xFF
        XCTAssertThrowsError(try Zip.extract(archive))
    }

    // MARK: - Backup

    func testBackupExportImport() throws {
        let source = try makeStore()
        let notebookID = try source.bootstrap(defaultNotebookName: "我的日记")
        let tag = try source.ensureTag(named: "旅行")
        _ = try source.createEntry(in: notebookID, body: "第一篇日记", tagIDs: [tag!.id])
        _ = try source.createEntry(in: notebookID, body: "第二篇日记")

        let (vault, _) = try makeVault(libraryID: source.libraryID)
        let backup = BackupService(store: source, vault: vault)
        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-\(UUID().uuidString).udiary")
        temporaryDirectories.append(archiveURL.deletingLastPathComponent())
        let count = try backup.export(to: archiveURL)
        XCTAssertEqual(count, 2)

        let target = try makeStore()
        let importer = BackupService(store: target, vault: vault)
        let report = try importer.import(from: archiveURL, passphrase: "correct horse battery staple")
        XCTAssertEqual(report.entriesAdded, 2)
        XCTAssertEqual(try target.notebooks().count, 1)
        XCTAssertEqual(try target.tags().count, 1)

        let notebooks = try target.notebooks()
        XCTAssertFalse(notebooks.isEmpty)
        let entries = try target.entries(in: notebooks[0].id)
        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(entries.contains { $0.body == "第一篇日记" })
    }

    func testBackupRejectsWrongPassphrase() throws {
        let source = try makeStore()
        let notebookID = try source.bootstrap(defaultNotebookName: "我的日记")
        _ = try source.createEntry(in: notebookID, body: "秘密")
        let (vault, _) = try makeVault(libraryID: source.libraryID)
        let service = BackupService(store: source, vault: vault)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("b-\(UUID().uuidString).udiary")
        try service.export(to: url)
        XCTAssertThrowsError(try service.import(from: url, passphrase: "wrong"))
    }

    // MARK: - Sync

    func testSyncUploadsAndPullsToSecondDevice() async throws {
        let client = MockWebDAVClient()
        let passphrase = "correct horse battery staple"

        let storeA = try makeStore()
        let notebookA = try storeA.bootstrap(defaultNotebookName: "我的日记")
        let (vaultA, _) = try makeVault(libraryID: storeA.libraryID, passphrase: passphrase)
        let tag = try XCTUnwrap(storeA.ensureTag(named: "灵感"))
        let uploadedEntry = try storeA.createEntry(in: notebookA, body: "从 A 上传的日记", tagIDs: [tag.id])
        let engineA = SyncEngine(store: storeA, client: client, vault: vaultA, maxRequestsPerSync: 500, requestInterval: 0)
        let outcomeA = try await engineA.sync()
        XCTAssertEqual(outcomeA.uploaded, 1)
        XCTAssertFalse(outcomeA.partial)

        let storeB = try makeStore()
        _ = try storeB.bootstrap(defaultNotebookName: "我的日记")
        let remoteParameters = try await fetchRemoteParameters(client)
        let vaultB = CryptoVault(libraryID: storeB.libraryID)
        try vaultB.unlock(passphrase: passphrase, parameters: remoteParameters)
        let engineB = SyncEngine(store: storeB, client: client, vault: vaultB, maxRequestsPerSync: 500, requestInterval: 0)
        let outcomeB = try await engineB.sync()

        XCTAssertEqual(outcomeB.downloaded, 1)
        let pulled = try XCTUnwrap(storeB.entry(uploadedEntry.id))
        XCTAssertEqual(pulled.body, "从 A 上传的日记")
        XCTAssertEqual(pulled.tagIDs, [tag.id])
        XCTAssertEqual(try storeB.tags().map(\.name), ["灵感"])
    }

    func testConflictKeepsBothVersionsAndLaterEditWins() async throws {
        let client = MockWebDAVClient()
        let passphrase = "correct horse battery staple"

        let storeA = try makeStore()
        let notebookA = try storeA.bootstrap(defaultNotebookName: "我的日记")
        let (vaultA, _) = try makeVault(libraryID: storeA.libraryID, passphrase: passphrase)
        let entry = try storeA.createEntry(in: notebookA, body: "原始内容")
        let engineA = SyncEngine(store: storeA, client: client, vault: vaultA, maxRequestsPerSync: 500, requestInterval: 0)
        _ = try await engineA.sync()

        // Device B pulls, then edits offline.
        let storeB = try makeStore()
        _ = try storeB.bootstrap(defaultNotebookName: "我的日记")
        let parametersB = try await fetchRemoteParameters(client)
        let vaultB = CryptoVault(libraryID: storeB.libraryID)
        try vaultB.unlock(passphrase: passphrase, parameters: parametersB)
        let engineB = SyncEngine(store: storeB, client: client, vault: vaultB, maxRequestsPerSync: 500, requestInterval: 0)
        _ = try await engineB.sync()

        XCTAssertNotNil(try storeB.entry(entry.id))
        _ = try storeB.updateEntry(entry.id, body: "B 的修改")
        // Ensure the later edit has a strictly later timestamp; the conflict
        // policy intentionally falls back to a stable device-ID tie-break.
        try await Task.sleep(nanoseconds: 10_000_000)
        _ = try storeA.updateEntry(entry.id, body: "A 的新内容")

        _ = try await engineA.sync()
        let outcomeB = try await engineB.sync()

        XCTAssertEqual(outcomeB.conflicts, 1)
        XCTAssertEqual(try storeB.openConflicts().count, 1)
        let resolved = try storeB.entry(entry.id)
        XCTAssertEqual(resolved?.body, "A 的新内容")
    }

    private func fetchRemoteParameters(_ client: MockWebDAVClient) async throws -> KDFParameters {
        let response = await client.get("UDiary/v1/meta/kdf.json")
        let data = try XCTUnwrap(response?.data)
        return try UDiaryJSON.decoder().decode(KDFParameters.self, from: data)
    }
}

// MARK: - Mock WebDAV

final class MockWebDAVClient: WebDAVClient, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: Data] = [:]
    private var etags: [String: String] = [:]
    private var directories: Set<String> = []
    private var counter = 0

    func snapshot() -> [String: Data] {
        lock.lock()
        defer { lock.unlock() }
        return files
    }

    func ensureDirectory(_ path: String) async throws {
        lock.lock()
        defer { lock.unlock() }
        var components: [String] = []
        for component in path.split(separator: "/") {
            components.append(String(component))
            directories.insert(components.joined(separator: "/"))
        }
    }

    func get(_ path: String) async -> WebDAVResponse? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = files[path] else { return nil }
        return WebDAVResponse(
            data: data,
            etag: etags[path],
            serverDate: Date(),
            statusCode: 200
        )
    }

    func put(_ data: Data, to path: String, ifMatch: String?) async throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        if !parent.isEmpty, !directories.contains(parent) {
            throw WebDAVError.http(status: 409, message: "parent collection missing: \(parent)")
        }
        if let ifMatch, etags[path] != ifMatch {
            throw WebDAVError.preconditionFailed
        }
        counter += 1
        let etag = "etag-\(counter)"
        files[path] = data
        etags[path] = etag
        return etag
    }

    func delete(_ path: String) async throws {
        lock.lock()
        defer { lock.unlock() }
        files[path] = nil
        etags[path] = nil
    }

    func list(_ path: String) async throws -> [WebDAVItem] {
        []
    }

    func testConnection() async throws {}
}
