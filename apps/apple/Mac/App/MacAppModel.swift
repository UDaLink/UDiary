import AppKit
import Foundation
import LocalAuthentication
import Observation
import UDiaryBackup
import UDiaryCrypto
import UDiaryDomain
import UDiaryStorage
import UDiarySync

@MainActor
@Observable
final class MacAppModel {
    enum LaunchState: Equatable {
        case setup
        case locked
        case ready
    }

    enum SidebarSelection: Hashable {
        case all
        case notebook(NotebookID)
        case tag(TagID)
    }

    enum SyncStatus: Equatable {
        case idle
        case running(String)
        case success(String)
        case failure(String)
    }

    private struct SyncTimeoutError: Error {}

    enum ModelError: LocalizedError {
        case noRemoteLibrary
        case noNotebook
        case locked

        var errorDescription: String? {
            switch self {
            case .noRemoteLibrary:
                return mLocalized("restore.noLibrary", "这个 WebDAV 目录里还没有予记的云端库")
            case .noNotebook:
                return mLocalized("mac.error.noNotebook", "还没有可用的日记本")
            case .locked:
                return mLocalized("mac.error.locked", "日记库还没有解锁")
            }
        }
    }

    private(set) var store: DiaryStore
    private(set) var vault: CryptoVault
    let settings: MacSettingsStore

    private(set) var launchState: LaunchState = .setup
    private(set) var kdfParameters: KDFParameters?

    var notebooks: [NotebookSummary] = []
    var tags: [Tag] = []
    var openConflicts: [ConflictRecord] = []
    var trashEntries: [DiaryEntry] = []

    var currentNotebookID: NotebookID?
    var sidebarSelection: SidebarSelection = .all
    var selectedEntryID: EntryID?

    /// The list currently shown in the middle column.
    var entries: [DiaryEntry] = []
    var searchText: String = "" {
        didSet { scheduleSearch() }
    }
    private(set) var searchResults: [DiaryEntry] = []

    var isAppLocked = false
    var isFocusMode = false
    var syncStatus: SyncStatus = .idle
    var isSyncing = false
    var lastError: String?

    var searchFocusRequest = 0
    var newNotebookRequest = 0

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var lastAutoSync: Date?
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var eventMonitor: Any?
    @ObservationIgnored private var activityTask: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    init() throws {
        let openedStore = try DiaryStore.open(at: try DiaryStore.defaultDatabaseURL())
        store = openedStore
        vault = CryptoVault(libraryID: openedStore.libraryID, cacheDerivedKey: false)
        settings = MacSettingsStore()

        if let raw = try openedStore.libraryMeta(key: "kdf_parameters"),
           let data = raw.data(using: .utf8) {
            guard let parameters = try? UDiaryJSON.decoder().decode(KDFParameters.self, from: data) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            kdfParameters = parameters
            // No silent keychain unlock: a cold launch always asks for the diary passphrase.
            launchState = .locked
        } else {
            launchState = .setup
        }
        startActivityMonitoring()

    }

    // MARK: - Derived

    var currentNotebook: NotebookSummary? {
        notebooks.first { $0.id == currentNotebookID }
    }

    var selectionTitle: String {
        switch sidebarSelection {
        case .all:
            return mLocalized("mac.sidebar.all", "所有日记")
        case let .notebook(id):
            return notebooks.first { $0.id == id }?.notebook.name
                ?? mLocalized("notebook.default.name", "我的日记")
        case let .tag(id):
            return "#" + (tags.first { $0.id == id }?.name ?? "")
        }
    }

    var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isTouchIDAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    var canCreateEntry: Bool {
        launchState == .ready && !notebooks.isEmpty
    }

    // MARK: - Lifecycle

    func completeSetup(passphrase: String) throws {
        let parameters = KDFParameters.random()
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        try persist(parameters)
        try savePassphraseCheck()
        _ = try store.bootstrap(defaultNotebookName: mLocalized("notebook.default.name", "我的日记"))
        launchState = .ready
        reload(initial: true)
    }

    func unlock(passphrase: String) throws {
        guard let parameters = kdfParameters else {
            throw CryptoError.invalidPassphrase
        }
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        try verifyPassphraseOrThrow()
        launchState = .ready
        reload(initial: true)
        Task { await autoSyncIfNeeded(force: true) }
    }

    func unlockForAppLock(passphrase: String) throws {
        guard let parameters = kdfParameters else { throw ModelError.locked }
        try vault.unlock(passphrase: passphrase, parameters: parameters)
        try verifyPassphraseOrThrow()
        isAppLocked = false
        lastActivity = Date()
    }

    func lockVault() {
        vault.lock()
        launchState = .locked
        isAppLocked = false
        selectedEntryID = nil
    }

    func lockUI() {
        guard launchState == .ready, settings.appLockEnabled, vault.isUnlocked else { return }
        isAppLocked = true
    }

    func unlockUIWithTouchID() async throws {
        guard settings.touchIDEnabled else {
            throw LAError(.biometryNotAvailable)
        }
        let context = LAContext()
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &policyError) else {
            throw policyError ?? LAError(.biometryNotAvailable)
        }
        let success = try await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: mLocalized("lock.reason", "解锁予记")
        )
        guard success else { throw LAError(.authenticationFailed) }
        isAppLocked = false
        lastActivity = Date()
    }

    // MARK: - Reloading

    func reload(initial: Bool = false) {
        guard launchState == .ready else { return }
        notebooks = (try? store.notebooks()) ?? []
        tags = (try? store.tags()) ?? []
        openConflicts = (try? store.openConflicts()) ?? []

        if currentNotebookID == nil || !notebooks.contains(where: { $0.id == currentNotebookID }) {
            let saved = store.currentNotebookID()
            currentNotebookID = notebooks.first(where: { $0.id == saved })?.id ?? notebooks.first?.id
            if let currentNotebookID {
                store.setCurrentNotebook(currentNotebookID)
            }
        }

        if initial {
            if let currentNotebookID {
                sidebarSelection = .notebook(currentNotebookID)
            } else {
                sidebarSelection = .all
            }
            selectedEntryID = nil
        } else if !isSelectionValid {
            if let currentNotebookID {
                sidebarSelection = .notebook(currentNotebookID)
            } else {
                sidebarSelection = .all
            }
        }

        refreshSearchResults()
        refreshEntries(selectFirst: initial || selectedEntryID == nil)
    }

    private var isSelectionValid: Bool {
        switch sidebarSelection {
        case .all:
            return true
        case let .notebook(id):
            return notebooks.contains { $0.id == id }
        case let .tag(id):
            return tags.contains { $0.id == id }
        }
    }

    func refreshNotebooks() {
        notebooks = (try? store.notebooks()) ?? []
    }

    func refreshEntries(selectFirst: Bool = false) {
        if isSearchActive {
            entries = searchResults
        } else {
            switch sidebarSelection {
            case .all:
                entries = (try? store.allEntries()) ?? []
            case let .notebook(id):
                entries = (try? store.entries(in: id)) ?? []
            case let .tag(id):
                entries = (try? store.entries(tagged: id)) ?? []
            }
        }

        if selectFirst || selectedEntryID == nil || !entries.contains(where: { $0.id == selectedEntryID }) {
            selectedEntryID = entries.first?.id
        }
    }

    func refreshSearchResults() {
        guard isSearchActive else {
            searchResults = []
            return
        }
        searchResults = (try? store.search(searchText.trimmingCharacters(in: .whitespacesAndNewlines))) ?? []
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            refreshEntries(selectFirst: false)
            return
        }
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self else { return }
            self.searchResults = (try? self.store.search(query)) ?? []
            self.refreshEntries(selectFirst: true)
        }
    }

    func requestSearchFocus() {
        searchFocusRequest += 1
    }

    func requestNewNotebook() {
        newNotebookRequest += 1
    }

    func selectSidebar(_ selection: SidebarSelection) {
        sidebarSelection = selection
        if case let .notebook(id) = selection {
            currentNotebookID = id
            store.setCurrentNotebook(id)
        }
        searchText = ""
        refreshEntries(selectFirst: true)
    }

    func selectEntry(_ id: EntryID?) {
        selectedEntryID = id
    }

    // MARK: - Notebooks

    @discardableResult
    func createNotebook(named name: String) -> Notebook? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let notebook = try? store.createNotebook(name: trimmed) else { return nil }
        reload()
        selectSidebar(.notebook(notebook.id))
        return notebook
    }

    func renameNotebook(_ id: NotebookID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? store.renameNotebook(id, to: trimmed)
        reload()
    }

    func deleteNotebook(_ id: NotebookID) {
        try? store.deleteNotebook(id)
        if currentNotebookID == id {
            currentNotebookID = nil
        }
        reload()
        refreshEntries(selectFirst: true)
    }

    // MARK: - Tags

    @discardableResult
    func ensureTag(named name: String) -> Tag? {
        let tag = try? store.ensureTag(named: name)
        tags = (try? store.tags()) ?? []
        return tag
    }

    func renameTag(_ id: TagID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? store.renameTag(id, to: trimmed)
        reload()
    }

    func deleteTag(_ id: TagID) {
        try? store.deleteTag(id)
        reload()
        refreshEntries(selectFirst: true)
    }

    // MARK: - Entries

    @discardableResult
    func createEntry() -> DiaryEntry? {
        guard launchState == .ready else { return nil }
        if notebooks.isEmpty {
            _ = try? store.bootstrap(defaultNotebookName: mLocalized("notebook.default.name", "我的日记"))
            reload()
        }
        guard let notebookID = currentNotebookID ?? notebooks.first?.id,
              let entry = try? store.createEntry(in: notebookID) else { return nil }
        currentNotebookID = notebookID
        store.setCurrentNotebook(notebookID)
        sidebarSelection = .notebook(notebookID)
        searchText = ""
        refreshEntries()
        refreshNotebooks()
        selectedEntryID = entry.id
        return entry
    }

    func entry(_ id: EntryID) -> DiaryEntry? {
        try? store.entry(id)
    }

    @discardableResult
    func saveEntry(_ id: EntryID, body: String, notebookID: NotebookID, datedAt: Date, tagIDs: [TagID]) -> DiaryEntry? {
        let updated = try? store.updateEntry(id, body: body, notebookID: notebookID, datedAt: datedAt, tagIDs: tagIDs)
        refreshEntries(selectFirst: selectedEntryID == nil)
        refreshNotebooks()
        return updated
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

    func discardEmptyEntry(_ id: EntryID) {
        guard let entry = try? store.entry(id),
              entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try? store.hardDeleteEntry(id)
        try? store.clearDraft(entryID: id)
        refreshEntries(selectFirst: true)
        refreshNotebooks()
    }

    func deleteEntry(_ id: EntryID) {
        try? store.deleteEntry(id)
        try? store.clearDraft(entryID: id)
        refreshEntries(selectFirst: true)
        refreshNotebooks()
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

    // MARK: - Conflicts

    func resolve(_ conflict: ConflictRecord, keep side: ConflictSide) {
        try? store.resolveConflict(conflict.id, keep: side)
        reload()
    }

    // MARK: - Sync

    func syncNow() async {
        guard launchState == .ready, vault.isUnlocked, !isSyncing else { return }
        guard let configuration = settings.configuration else {
            syncStatus = .failure(mLocalized("sync.notConfigured", "尚未配置 WebDAV"))
            return
        }

        isSyncing = true
        defer { isSyncing = false }
        syncStatus = .running(mLocalized("sync.preparing", "准备同步…"))

        let client = HTTPWebDAVClient(configuration: configuration)
        let engine = SyncEngine(store: store, client: client, vault: vault) { [weak self] progress in
            Task { @MainActor in
                guard let self else { return }
                self.syncStatus = .running(self.describe(progress))
            }
        }

        do {
            let outcome = try await withThrowingTaskGroup(of: SyncOutcome.self) { group in
                group.addTask { try await engine.sync() }
                group.addTask {
                    try await Task.sleep(nanoseconds: 75_000_000_000)
                    throw SyncTimeoutError()
                }
                defer { group.cancelAll() }
                guard let result = try await group.next() else { throw SyncTimeoutError() }
                return result
            }
            settings.lastSyncAt = Date()
            syncStatus = .success(outcome.summary)
            reload()
        } catch is SyncTimeoutError {
            syncStatus = .failure(mLocalized("mac.sync.error.timeout", "同步超时，请检查网络或 WebDAV 设置。"))
        } catch {
            syncStatus = .failure(errorText(error))
        }
    }

    func autoSyncIfNeeded(force: Bool) async {
        guard launchState == .ready, vault.isUnlocked, settings.isSyncConfigured, !isSyncing else { return }
        if !force, let lastAutoSync, Date().timeIntervalSince(lastAutoSync) < 60 { return }
        lastAutoSync = Date()
        await syncNow()
    }

    func testConnection() async throws {
        guard let configuration = settings.configuration else {
            throw WebDAVError.invalidResponse(mLocalized("sync.notConfigured", "尚未配置 WebDAV"))
        }
        try await HTTPWebDAVClient(configuration: configuration).testConnection()
    }

    private func describe(_ progress: SyncProgress) -> String {
        switch progress.phase {
        case .preparing:
            return mLocalized("sync.preparing", "准备同步…")
        case .downloading:
            return mLocalized("sync.downloading", "正在下载") + " \(progress.completed)/\(progress.total)"
        case .uploading:
            return mLocalized("sync.uploading", "正在上传") + " \(progress.completed)/\(progress.total)"
        case .indexing:
            return mLocalized("sync.indexing", "正在写入索引…")
        case .finished:
            return progress.message ?? mLocalized("sync.finished", "同步完成")
        }
    }

    // MARK: - Setup restore

    @discardableResult
    func restoreBackupForSetup(from url: URL, passphrase: String) throws -> DiaryStore.ImportReport {
        let inspection = try BackupService.inspect(from: url, passphrase: passphrase)
        try store.adoptLibraryID(inspection.payload.libraryId)

        let restoredVault = CryptoVault(libraryID: store.libraryID, cacheDerivedKey: false)
        try restoredVault.unlock(passphrase: passphrase, parameters: inspection.manifest.kdf)

        let report = try store.mergeImported(
            notebooks: inspection.payload.notebooks,
            tags: inspection.payload.tags,
            entries: inspection.payload.entries
        )
        vault = restoredVault
        try persist(inspection.manifest.kdf)
        try savePassphraseCheck()
        launchState = .ready
        reload(initial: true)
        return report
    }

    @discardableResult
    func restoreFromCloud(configuration: WebDAVConfiguration, passphrase: String) async throws -> SyncOutcome {
        let client = HTTPWebDAVClient(configuration: configuration)
        let engine = SyncEngine(store: store, client: client, vault: vault)
        guard let remoteParameters = try await engine.remoteKDFParameters() else {
            throw ModelError.noRemoteLibrary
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
        reload(initial: true)
        return outcome
    }

    private func persist(_ parameters: KDFParameters) throws {
        let data = try UDiaryJSON.encoder().encode(parameters)
        try store.setLibraryMeta(key: "kdf_parameters", value: String(decoding: data, as: UTF8.self))
        kdfParameters = parameters
    }

    private static let passphraseCheckKey = "passphrase_check"

    /// Store an authenticated token so a wrong password is rejected at unlock time.
    private func savePassphraseCheck() throws {
        let envelope = try vault.makePassphraseCheck()
        try store.setLibraryMeta(
            key: Self.passphraseCheckKey,
            value: envelope.base64EncodedString()
        )
    }

    private func verifyPassphraseOrThrow() throws {
        guard let raw = try store.libraryMeta(key: Self.passphraseCheckKey),
              let envelope = Data(base64Encoded: raw) else {
            // Libraries created before this check existed still unlock as before.
            return
        }
        guard vault.verifyPassphraseCheck(envelope) else {
            vault.lock()
            throw CryptoError.invalidPassphrase
        }
    }

    // MARK: - Backup

    @discardableResult
    func exportBackup(to url: URL) throws -> Int {
        try BackupService(store: store, vault: vault).export(to: url)
    }

    @discardableResult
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

    // MARK: - Auto-lock

    private func startActivityMonitoring() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel, .flagsChanged]
        ) { [weak self] event in
            guard let self else { return event }
            Task { @MainActor in self.lastActivity = Date() }
            return event
        }

        activityTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self else { return }
                self.checkAutoLock()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.lockUI() }
        }
    }

    private func checkAutoLock() {
        guard launchState == .ready,
              settings.appLockEnabled,
              settings.autoLockMinutes > 0,
              !isAppLocked,
              vault.isUnlocked else { return }
        let idle = Date().timeIntervalSince(lastActivity)
        if idle >= Double(settings.autoLockMinutes * 60) {
            lockUI()
        }
    }

    func noteUserActivity() {
        lastActivity = Date()
    }

    // MARK: - Helpers

    func errorText(_ error: Error) -> String {
        if let webdav = error as? WebDAVError {
            switch webdav {
            case .unauthorized:
                return mLocalized("mac.sync.error.auth", "账号或应用密码不正确，请检查后重试。")
            case .rateLimited:
                return mLocalized("mac.sync.error.rateLimited", "同步请求太频繁，请稍后再试。")
            case let .http(status, _):
                return String(format: mLocalized("mac.sync.error.http", "服务器返回错误（HTTP %d）。"), status)
            case .preconditionFailed, .invalidResponse:
                return mLocalized("mac.sync.error.invalid", "服务器响应无法识别，请检查 WebDAV 地址和目录。")
            }
        }
        if let localizedError = error as? LocalizedError, let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }

    func hasDraft(_ id: EntryID) -> Bool {
        (try? store.draft(entryID: id)) != nil
    }
}
