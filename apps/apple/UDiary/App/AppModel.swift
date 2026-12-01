import Foundation
import Observation
import UDiaryBackup
import UDiaryCrypto
import UDiaryDomain
import UDiaryStorage
import UDiarySync

/// Small localization helper: falls back to a readable string when a key is missing,
/// which keeps development builds from showing raw keys.
func localized(_ key: String, _ fallback: String) -> String {
    let value = String(localized: String.LocalizationValue(key))
    return value == key ? fallback : value
}

@MainActor
@Observable
final class AppModel {
    enum LaunchState: Equatable {
        case setup
        case locked
        case ready
    }

    enum SyncStatus: Equatable {
        case idle
        case running(String)
        case success(String)
        case failure(String)
    }

    enum RestoreError: LocalizedError {
        case noRemoteLibrary

        var errorDescription: String? {
            localized("restore.noLibrary", "这个 WebDAV 目录里还没有予记的云端库")
        }
    }

    let store: DiaryStore
    let vault: CryptoVault
    let settings: SettingsStore

    private(set) var launchState: LaunchState = .setup
    private(set) var kdfParameters: KDFParameters?

    var notebooks: [NotebookSummary] = []
    var currentNotebookID: NotebookID?
    var entries: [DiaryEntry] = []
    var tags: [Tag] = []
    var openConflicts: [ConflictRecord] = []
    var trashEntries: [DiaryEntry] = []

    var syncStatus: SyncStatus = .idle
    var isSyncing = false
    var isAppLocked = false
    var lastError: String?

    init() throws {
        store = try DiaryStore.open(at: try DiaryStore.defaultDatabaseURL())
        _ = try store.bootstrap(defaultNotebookName: localized("notebook.default.name", "我的日记"))
        vault = CryptoVault(libraryID: store.libraryID)
        settings = SettingsStore()

        if let raw = try store.libraryMeta(key: "kdf_parameters"),
           let data = raw.data(using: .utf8),
           let parameters = try? UDiaryJSON.decoder().decode(KDFParameters.self, from: data) {
            kdfParameters = parameters
            launchState = vault.unlockFromCache(parameters: parameters) ? .ready : .locked
        } else {
            launchState = .setup
        }
        reload()
    }

    // MARK: - Derived

    var currentNotebook: NotebookSummary? {
        notebooks.first { $0.id == currentNotebookID }
    }

    var hasEncryptionKey: Bool {
        kdfParameters != nil
    }

    // MARK: - Loading

    func reload() {
        guard launchState == .ready else { return }
        notebooks = (try? store.notebooks()) ?? []

        if currentNotebookID == nil || !notebooks.contains(where: { $0.id == currentNotebookID }) {
            let saved = store.currentNotebookID()
            currentNotebookID = notebooks.first(where: { $0.id == saved })?.id ?? notebooks.first?.id
        }

        refreshEntries()
        tags = (try? store.tags()) ?? []
        openConflicts = (try? store.openConflicts()) ?? []
    }

    func refreshEntries() {
        guard let id = currentNotebookID else {
            entries = []
            return
        }
        entries = (try? store.entries(in: id)) ?? []
    }

    func selectNotebook(_ id: NotebookID) {
        currentNotebookID = id
        store.setCurrentNotebook(id)
        refreshEntries()
    }

    // MARK: - Notebooks

    @discardableResult
    func createNotebook(named name: String) -> Notebook? {
        guard let notebook = try? store.createNotebook(name: name) else { return nil }
        reload()
        selectNotebook(notebook.id)
        return notebook
    }

    func renameNotebook(_ id: NotebookID, to name: String) {
        try? store.renameNotebook(id, to: name)
        reload()
    }

    func deleteNotebook(_ id: NotebookID) {
        try? store.deleteNotebook(id)
        if currentNotebookID == id {
            currentNotebookID = nil
        }
        reload()
    }

    // MARK: - Entries

    @discardableResult
    func createEntry() -> DiaryEntry? {
        guard let notebookID = currentNotebookID else { return nil }
        guard let entry = try? store.createEntry(in: notebookID) else { return nil }
        refreshEntries()
        return entry
    }

    func saveEntry(_ id: EntryID, body: String, notebookID: NotebookID, datedAt: Date, tagIDs: [TagID]) {
        _ = try? store.updateEntry(id, body: body, notebookID: notebookID, datedAt: datedAt, tagIDs: tagIDs)
        refreshEntries()
        tags = (try? store.tags()) ?? []
    }

    func saveDraft(_ id: EntryID, body: String) {
        try? store.saveDraft(entryID: id, body: body)
    }

    func draft(for id: EntryID) -> String? {
        try? store.draft(entryID: id)
    }

    func clearDraft(_ id: EntryID) {
        try? store.clearDraft(entryID: id)
    }

    func deleteEntry(_ id: EntryID) {
        try? store.deleteEntry(id)
        try? store.clearDraft(entryID: id)
        refreshEntries()
    }

    func discardEmptyEntry(_ id: EntryID) {
        guard let entry = try? store.entry(id), entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        try? store.hardDeleteEntry(id)
        try? store.clearDraft(entryID: id)
        refreshEntries()
    }

    func loadTrash() {
        trashEntries = (try? store.deletedEntries()) ?? []
    }

    func restoreFromTrash(_ id: EntryID) {
        try? store.restoreEntry(id)
        loadTrash()
        reload()
    }

    func permanentlyDelete(_ id: EntryID) {
        try? store.hardDeleteEntry(id)
        loadTrash()
        reload()
    }

    // MARK: - Tags

    @discardableResult
    func ensureTag(_ name: String) -> Tag? {
        let tag = try? store.ensureTag(named: name)
        tags = (try? store.tags()) ?? []
        return tag
    }

    func renameTag(_ id: TagID, to name: String) {
        try? store.renameTag(id, to: name)
        tags = (try? store.tags()) ?? []
    }

    func deleteTag(_ id: TagID) {
        try? store.deleteTag(id)
        tags = (try? store.tags()) ?? []
    }

    // MARK: - Conflicts

    func resolve(_ conflict: ConflictRecord, keep side: ConflictSide) {
        try? store.resolveConflict(conflict.id, keep: side)
        reload()
    }

    // MARK: - Encryption

    func completeSetup(passphrase: String) throws {
        let parameters = KDFParameters.random()
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        try persist(parameters)
        try savePassphraseCheck()
        launchState = .ready
        reload()
    }

    func unlock(passphrase: String) throws {
        guard let parameters = kdfParameters else {
            throw CryptoError.invalidPassphrase
        }
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        try verifyPassphraseOrThrow()
        launchState = .ready
        reload()
    }

    func lockVault() {
        vault.lock()
        launchState = .locked
    }

    /// Restores an existing cloud library on a new device: pull the KDF salt first,
    /// derive the key from the user's passphrase, then run a normal merge sync.
    @discardableResult
    func restoreLibrary(configuration: WebDAVConfiguration, passphrase: String) async throws -> SyncOutcome {
        let client = HTTPWebDAVClient(configuration: configuration)
        let engine = SyncEngine(store: store, client: client, vault: vault)
        guard let remoteParameters = try await engine.remoteKDFParameters() else {
            throw RestoreError.noRemoteLibrary
        }
        try vault.unlock(passphrase: passphrase, parameters: remoteParameters)
        let outcome = try await engine.sync()
        try persist(remoteParameters)
        try savePassphraseCheck()

        settings.serverURL = configuration.baseURL.absoluteString
        settings.username = configuration.username
        settings.password = configuration.password
        settings.rootPath = configuration.rootPath
        settings.lastSyncAt = Date()

        launchState = .ready
        reload()
        return outcome
    }

    private func persist(_ parameters: KDFParameters) throws {
        let data = try UDiaryJSON.encoder().encode(parameters)
        try store.setLibraryMeta(key: "kdf_parameters", value: String(decoding: data, as: UTF8.self))
        kdfParameters = parameters
    }

    private static let passphraseCheckKey = "passphrase_check"

    private func savePassphraseCheck() throws {
        let envelope = try vault.makePassphraseCheck()
        try store.setLibraryMeta(
            key: Self.passphraseCheckKey,
            value: envelope.base64EncodedString()
        )
    }

    private func verifyPassphraseOrThrow() throws {
        guard let raw = try store.libraryMeta(key: Self.passphraseCheckKey),
              let envelope = Data(base64Encoded: raw) else { return }
        guard vault.verifyPassphraseCheck(envelope) else {
            vault.lock()
            throw CryptoError.invalidPassphrase
        }
    }

    // MARK: - Sync

    func syncNow() async {
        guard launchState == .ready, !isSyncing else { return }
        guard let configuration = settings.configuration else {
            syncStatus = .failure(localized("sync.notConfigured", "尚未配置 WebDAV"))
            return
        }

        isSyncing = true
        syncStatus = .running(localized("sync.preparing", "准备同步…"))

        let client = HTTPWebDAVClient(configuration: configuration)
        let engine = SyncEngine(store: store, client: client, vault: vault) { [weak self] progress in
            Task { @MainActor in
                guard let self else { return }
                self.syncStatus = .running(self.describe(progress))
            }
        }

        do {
            let outcome = try await engine.sync()
            settings.lastSyncAt = Date()
            syncStatus = .success(outcome.summary)
            reload()
        } catch {
            syncStatus = .failure(errorText(error))
        }
        isSyncing = false
    }

    func testConnection() async throws {
        guard let configuration = settings.configuration else {
            throw WebDAVError.invalidResponse(localized("sync.notConfigured", "尚未配置 WebDAV"))
        }
        try await HTTPWebDAVClient(configuration: configuration).testConnection()
    }

    private func describe(_ progress: SyncProgress) -> String {
        switch progress.phase {
        case .preparing:
            return localized("sync.preparing", "准备同步…")
        case .downloading:
            return localized("sync.downloading", "正在下载") + " \(progress.completed)/\(progress.total)"
        case .uploading:
            return localized("sync.uploading", "正在上传") + " \(progress.completed)/\(progress.total)"
        case .indexing:
            return localized("sync.indexing", "正在写入索引…")
        case .finished:
            return progress.message ?? localized("sync.finished", "同步完成")
        }
    }

    private func errorText(_ error: Error) -> String {
        if let localizedError = error as? LocalizedError, let description = localizedError.errorDescription {
            return description
        }
        return (error as? CustomStringConvertible)?.description ?? error.localizedDescription
    }

    // MARK: - Backup

    func exportBackup(to url: URL) throws -> Int {
        try BackupService(store: store, vault: vault).export(to: url)
    }

    func importBackup(from url: URL, passphrase: String) throws -> DiaryStore.ImportReport {
        let report = try BackupService(store: store, vault: vault).import(from: url, passphrase: passphrase)
        reload()
        return report
    }

    func backupFileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "UDiary-\(formatter.string(from: Date())).udiary"
    }

    // MARK: - App lock (UI gate only; the encryption key stays available for background sync)

    func lockUI() {
        guard settings.appLockEnabled else { return }
        isAppLocked = true
    }
}
