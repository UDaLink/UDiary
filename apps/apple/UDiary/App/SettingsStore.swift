import Foundation
import Observation
import UDiaryCrypto
import UDiaryDomain
import UDiarySync

@MainActor
@Observable
final class SettingsStore {
    private let defaults: UserDefaults
    private let keychain = KeychainStore(service: "com.udalink.udiary.webdav")

    var serverURL: String {
        didSet { defaults.set(serverURL, forKey: "webdav.server") }
    }
    var username: String {
        didSet { defaults.set(username, forKey: "webdav.username") }
    }
    var rootPath: String {
        didSet { defaults.set(rootPath, forKey: "webdav.root") }
    }
    var password: String {
        didSet {
            if password.isEmpty {
                keychain.delete(account: "password")
            } else {
                try? keychain.save(Data(password.utf8), account: "password")
            }
        }
    }
    var appLockEnabled: Bool {
        didSet { defaults.set(appLockEnabled, forKey: "security.appLock") }
    }
    var lastSyncAt: Date? {
        didSet { defaults.set(lastSyncAt, forKey: "sync.lastAt") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.serverURL = defaults.string(forKey: "webdav.server") ?? "https://dav.jianguoyun.com/dav/"
        self.username = defaults.string(forKey: "webdav.username") ?? ""
        self.rootPath = defaults.string(forKey: "webdav.root") ?? "UDiary/v1"
        self.password = keychain.load(account: "password")
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        self.appLockEnabled = defaults.bool(forKey: "security.appLock")
        self.lastSyncAt = defaults.object(forKey: "sync.lastAt") as? Date
    }

    var isSyncConfigured: Bool {
        URL(string: serverURL) != nil && !username.isEmpty && !password.isEmpty
    }

    var configuration: WebDAVConfiguration? {
        guard isSyncConfigured, let url = URL(string: serverURL) else { return nil }
        return WebDAVConfiguration(
            baseURL: url,
            username: username,
            password: password,
            rootPath: rootPath.isEmpty ? "UDiary/v1" : rootPath
        )
    }
}
