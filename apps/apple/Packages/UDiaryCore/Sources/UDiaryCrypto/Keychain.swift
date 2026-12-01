import CryptoKit
import Foundation
import Security

public final class KeychainStore: @unchecked Sendable {
    public static let shared = KeychainStore()

    private let service: String

    public init(service: String = "com.udalink.udiary.keys") {
        self.service = service
    }

    public func save(_ data: Data, account: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)

        var attributes = base
        attributes[kSecValueData as String] = data
        #if os(iOS)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecAttrSynchronizable as String] = false
        #endif

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw CryptoError.keychain(status) }
    }

    public func load(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Holds the library's derived key. The key is cached in the Keychain with
/// `AfterFirstUnlockThisDeviceOnly`, which is what makes silent background sync possible
/// after the first unlock following a reboot.
public final class CryptoVault: @unchecked Sendable {
    public let libraryID: String
    public private(set) var parameters: KDFParameters?

    private let keychain: KeychainStore
    private let cachesDerivedKey: Bool
    private let mutex = NSLock()
    private var key: SymmetricKey?

    /// `cachesDerivedKey` is true on iOS so background sync can continue silently.
    /// macOS passes false: the passphrase-derived key only lives in memory, so a cold
    /// launch always requires the diary password.
    public init(libraryID: String, keychain: KeychainStore = .shared, cacheDerivedKey: Bool = true) {
        self.libraryID = libraryID
        self.keychain = keychain
        self.cachesDerivedKey = cacheDerivedKey
    }

    public var isUnlocked: Bool {
        mutex.lock()
        defer { mutex.unlock() }
        return key != nil
    }

    /// One key per installation: the library identifier can be adopted from the cloud later.
    private var account: String { "library:primary" }

    public func setParameters(_ parameters: KDFParameters) {
        mutex.lock()
        defer { mutex.unlock() }
        self.parameters = parameters
    }

    /// Derives the key with Argon2id and caches it for subsequent launches.
    @discardableResult
    public func unlock(passphrase: String, parameters: KDFParameters) throws -> SymmetricKey {
        let derived = try KeyDerivation.key(passphrase: passphrase, parameters: parameters)
        mutex.lock()
        self.parameters = parameters
        self.key = derived
        mutex.unlock()

        if cachesDerivedKey {
            try? keychain.save(derived.withUnsafeBytes { Data($0) }, account: account)
        }
        return derived
    }

    /// Restores the cached key without asking the user. Returns false when the cache is gone
    /// (new device, app reinstall, keychain cleared) and the passphrase must be entered.
    @discardableResult
    public func unlockFromCache(parameters: KDFParameters) -> Bool {
        guard cachesDerivedKey else { return false }
        guard let raw = keychain.load(account: account), raw.count == 32 else { return false }
        mutex.lock()
        self.parameters = parameters
        self.key = SymmetricKey(data: raw)
        mutex.unlock()
        return true
    }

    public func lock() {
        mutex.lock()
        key = nil
        mutex.unlock()
    }

    /// Small authenticated token kept in library metadata. Decrypting it proves the
    /// passphrase-derived key is correct without storing the passphrase or its hash.
    public func makePassphraseCheck() throws -> Data {
        guard let key, let parameters else { throw CryptoError.invalidPassphrase }
        return try Envelope.seal(
            Data("UDiary passphrase check".utf8),
            key: key,
            context: CryptoContext.passphraseCheck,
            parameters: parameters
        )
    }

    public func verifyPassphraseCheck(_ envelope: Data) -> Bool {
        guard let key else { return false }
        return (try? Envelope.open(
            envelope,
            key: key,
            context: CryptoContext.passphraseCheck
        )) != nil
    }

    public func seal(_ plaintext: Data, context: String) throws -> Data {
        guard let key, let parameters else { throw CryptoError.invalidPassphrase }
        return try Envelope.seal(plaintext, key: key, context: context, parameters: parameters)
    }

    public func open(_ envelope: Data, context: String) throws -> Data {
        guard let key else { throw CryptoError.invalidPassphrase }
        return try Envelope.open(envelope, key: key, context: context)
    }

    public func exportKey() throws -> SymmetricKey {
        mutex.lock()
        defer { mutex.unlock() }
        guard let key else { throw CryptoError.invalidPassphrase }
        return key
    }

    public func forgetCachedKey() {
        keychain.delete(account: account)
        lock()
    }
}
