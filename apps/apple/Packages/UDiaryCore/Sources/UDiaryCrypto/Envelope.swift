import CryptoKit
import Foundation
import Security
import UDiaryDomain

public struct KDFParameters: Codable, Equatable, Sendable {
    public var algorithm: String
    public var version: UInt32
    public var memoryKiB: UInt32
    public var iterations: UInt32
    public var parallelism: UInt32
    public var salt: Data

    public init(
        algorithm: String = "argon2id",
        version: UInt32 = Argon2.version,
        memoryKiB: UInt32 = 65_536,
        iterations: UInt32 = 3,
        parallelism: UInt32 = 1,
        salt: Data
    ) {
        self.algorithm = algorithm
        self.version = version
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.parallelism = parallelism
        self.salt = salt
    }

    public static func random() -> KDFParameters {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        return KDFParameters(salt: salt)
    }
}

public enum KeyDerivation {
    /// NFKC normalization keeps passphrases identical across iOS, Android, HarmonyOS and Windows.
    public static func normalize(_ passphrase: String) -> String {
        passphrase.precomposedStringWithCanonicalMapping
    }

    public static func key(passphrase: String, parameters: KDFParameters) throws -> SymmetricKey {
        let normalized = normalize(passphrase)
        guard !normalized.isEmpty else { throw CryptoError.invalidPassphrase }
        let raw = try Argon2.idHash(
            password: Data(normalized.utf8),
            salt: parameters.salt,
            iterations: parameters.iterations,
            memoryKiB: parameters.memoryKiB,
            parallelism: parameters.parallelism
        )
        return SymmetricKey(data: raw)
    }
}

/// Binary envelope shared by cloud files and backup payloads.
///
/// ```
/// magic "UDY1" | kdf id (1) | m (u32 LE) | t (u32 LE) | p (u32 LE)
/// salt length (u8) | salt | nonce (12) | ciphertext | tag (16)
/// ```
/// The AAD covers every header byte except the nonce plus a context string such as
/// `entry:<uuid>`, so a file cannot be swapped for another one without detection.
public enum Envelope {
    public static let magic = Data([0x55, 0x44, 0x59, 0x31]) // "UDY1"
    public static let kdfArgon2id: UInt8 = 1
    public static let nonceLength = 12
    public static let tagLength = 16
    public static let fixedHeaderLength = 4 + 1 + 4 + 4 + 4 + 1

    public static func seal(
        _ plaintext: Data,
        key: SymmetricKey,
        context: String,
        parameters: KDFParameters
    ) throws -> Data {
        guard parameters.salt.count <= 255 else {
            throw CryptoError.invalidEnvelope("salt too long")
        }

        var header = Data()
        header.append(magic)
        header.append(kdfArgon2id)
        header.append(littleEndian: parameters.memoryKiB)
        header.append(littleEndian: parameters.iterations)
        header.append(littleEndian: parameters.parallelism)
        header.append(UInt8(parameters.salt.count))
        header.append(parameters.salt)

        var nonceBytes = Data(count: nonceLength)
        _ = nonceBytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        let nonce = try AES.GCM.Nonce(data: nonceBytes)
        let aad = header + Data(context.utf8)
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)

        var output = header
        output.append(nonceBytes)
        output.append(sealed.ciphertext)
        output.append(sealed.tag)
        return output
    }

    public static func open(_ envelope: Data, key: SymmetricKey, context: String) throws -> Data {
        let parsed = try parse(envelope)
        let aad = parsed.headerWithoutNonce + Data(context.utf8)
        let nonce = try AES.GCM.Nonce(data: parsed.nonce)
        let box = try AES.GCM.SealedBox(
            nonce: nonce,
            ciphertext: parsed.ciphertext,
            tag: parsed.tag
        )
        do {
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw CryptoError.authenticationFailed
        }
    }

    public static func parameters(of envelope: Data) throws -> KDFParameters {
        try parse(envelope).parameters
    }

    // MARK: - Parsing

    struct Parsed {
        var parameters: KDFParameters
        var headerWithoutNonce: Data
        var nonce: Data
        var ciphertext: Data
        var tag: Data
    }

    static func parse(_ data: Data) throws -> Parsed {
        guard data.count >= fixedHeaderLength + nonceLength + tagLength else {
            throw CryptoError.invalidEnvelope("too short")
        }
        guard data.prefix(4) == magic else {
            throw CryptoError.invalidEnvelope("bad magic")
        }
        guard data[4] == kdfArgon2id else {
            throw CryptoError.unsupportedVersion
        }

        let memory = readUInt32(data, 5)
        let iterations = readUInt32(data, 9)
        let parallelism = readUInt32(data, 13)
        let saltLength = Int(data[17])
        let headerLength = fixedHeaderLength + saltLength
        guard data.count >= headerLength + nonceLength + tagLength else {
            throw CryptoError.invalidEnvelope("truncated header")
        }

        let salt = data.subdata(in: 18..<(18 + saltLength))
        let headerWithoutNonce = data.subdata(in: 0..<headerLength)
        let nonce = data.subdata(in: headerLength..<(headerLength + nonceLength))
        let ciphertextStart = headerLength + nonceLength
        let ciphertext = data.subdata(in: ciphertextStart..<(data.count - tagLength))
        let tag = data.subdata(in: (data.count - tagLength)..<data.count)

        let parameters = KDFParameters(
            algorithm: "argon2id",
            version: Argon2.version,
            memoryKiB: memory,
            iterations: iterations,
            parallelism: parallelism,
            salt: salt
        )
        return Parsed(
            parameters: parameters,
            headerWithoutNonce: headerWithoutNonce,
            nonce: nonce,
            ciphertext: ciphertext,
            tag: tag
        )
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        var value: UInt32 = 0
        for index in 0..<4 {
            value |= UInt32(data[offset + index]) << (8 * UInt32(index))
        }
        return value
    }
}

private extension Data {
    mutating func append(littleEndian value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}

/// Generates human-transcribable recovery codes (Crockford base32, no I/L/O/U).
public enum RecoveryCode {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    public static func generate(groups: Int = 5, groupLength: Int = 4) -> String {
        var characters: [Character] = []
        let total = groups * groupLength
        var random = Data(count: total)
        _ = random.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        for byte in random {
            characters.append(alphabet[Int(byte) % alphabet.count])
        }
        return stride(from: 0, to: characters.count, by: groupLength)
            .map { String(characters[$0..<min($0 + groupLength, characters.count)]) }
            .joined(separator: "-")
    }
}

/// Domain separation for every encrypted blob. Changing a context string is a
/// format-breaking change.
public enum CryptoContext {
    public static let index = "udiary:v1:index"
    public static let notebooks = "udiary:v1:notebooks"
    public static let tags = "udiary:v1:tags"
    public static let backupPayload = "udiary:v1:backup"
    public static let passphraseCheck = "udiary:v1:passphrase-check"

    public static func entry(_ id: EntryID) -> String {
        "udiary:v1:entry:\(id.description)"
    }
}
