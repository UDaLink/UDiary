import Foundation
import Observation
import UDiaryCrypto
import UDiaryDomain
import UDiarySync

@MainActor
@Observable
final class MacSettingsStore {
    private let defaults: UserDefaults
    private let keychain = KeychainStore(service: "com.udalink.udiary.mac.webdav")

    var serverURL: String {
        didSet { defaults.set(serverURL, forKey: "mac.webdav.server") }
    }
    var username: String {
        didSet { defaults.set(username, forKey: "mac.webdav.username") }
    }
    var rootPath: String {
        didSet { defaults.set(rootPath, forKey: "mac.webdav.root") }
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
        didSet { defaults.set(appLockEnabled, forKey: "mac.security.appLock") }
    }
    var touchIDEnabled: Bool {
        didSet { defaults.set(touchIDEnabled, forKey: "mac.security.touchID") }
    }
    /// 0 means never.
    var autoLockMinutes: Int {
        didSet { defaults.set(autoLockMinutes, forKey: "mac.security.autoLockMinutes") }
    }
    var lastSyncAt: Date? {
        didSet { defaults.set(lastSyncAt, forKey: "mac.sync.lastAt") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.serverURL = defaults.string(forKey: "mac.webdav.server") ?? "https://dav.jianguoyun.com/dav/"
        self.username = defaults.string(forKey: "mac.webdav.username") ?? ""
        self.rootPath = defaults.string(forKey: "mac.webdav.root") ?? "UDiary/v1"
        self.password = keychain.load(account: "password")
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        self.appLockEnabled = defaults.object(forKey: "mac.security.appLock") as? Bool ?? true
        self.touchIDEnabled = defaults.object(forKey: "mac.security.touchID") as? Bool ?? true
        self.autoLockMinutes = defaults.object(forKey: "mac.security.autoLockMinutes") as? Int ?? 5
        self.lastSyncAt = defaults.object(forKey: "mac.sync.lastAt") as? Date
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

    var autoLockLabel: String {
        switch autoLockMinutes {
        case 0: return mLocalized("mac.autoLock.never", "永不")
        case 1: return mLocalized("mac.autoLock.one", "1 分钟")
        case 5: return mLocalized("mac.autoLock.five", "5 分钟")
        case 15: return mLocalized("mac.autoLock.fifteen", "15 分钟")
        case 30: return mLocalized("mac.autoLock.thirty", "30 分钟")
        default: return "\(autoLockMinutes) " + mLocalized("mac.minutes", "分钟")
        }
    }
}
