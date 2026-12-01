import Foundation
import CArgon2

public enum CryptoError: Error, CustomStringConvertible, Sendable {
    case argon2Failed(code: Int32)
    case invalidEnvelope(String)
    case unsupportedVersion
    case authenticationFailed
    case invalidPassphrase
    case keychain(OSStatus)

    public var description: String {
        switch self {
        case let .argon2Failed(code): return "Argon2 failed with code \(code)"
        case let .invalidEnvelope(reason): return "Invalid envelope: \(reason)"
        case .unsupportedVersion: return "Unsupported envelope version"
        case .authenticationFailed: return "Authentication failed"
        case .invalidPassphrase: return "Invalid passphrase"
        case let .keychain(status): return "Keychain error \(status)"
        }
    }
}

/// Argon2id v1.3 (0x13), the reference C implementation vendored under `CArgon2`.
public enum Argon2 {
    public static let version: UInt32 = 0x13

    public static func idHash(
        password: Data,
        salt: Data,
        iterations: UInt32,
        memoryKiB: UInt32,
        parallelism: UInt32,
        outputLength: Int = 32
    ) throws -> Data {
        var output = Data(count: outputLength)
        let result: Int32 = output.withUnsafeMutableBytes { outputBuffer in
            password.withUnsafeBytes { passwordBuffer in
                salt.withUnsafeBytes { saltBuffer in
                    argon2id_hash_raw(
                        iterations,
                        memoryKiB,
                        parallelism,
                        passwordBuffer.baseAddress,
                        passwordBuffer.count,
                        saltBuffer.baseAddress,
                        saltBuffer.count,
                        outputBuffer.baseAddress,
                        outputBuffer.count
                    )
                }
            }
        }
        guard result == 0 else { throw CryptoError.argon2Failed(code: result) }
        return output
    }
}
