import Compression
import Foundation

public enum ZipError: Error, CustomStringConvertible {
    case invalidArchive(String)
    case unsupported(String)
    case checksumMismatch(String)

    public var description: String {
        switch self {
        case let .invalidArchive(reason): return "Invalid ZIP archive: \(reason)"
        case let .unsupported(feature): return "Unsupported ZIP feature: \(feature)"
        case let .checksumMismatch(name): return "Checksum mismatch: \(name)"
        }
    }
}

public struct ZipEntry {
    public let name: String
    public let data: Data
    public let modified: Date

    public init(name: String, data: Data, modified: Date = Date()) {
        self.name = name
        self.data = data
        self.modified = modified
    }
}

/// Minimal ZIP writer (store only) and reader (store + deflate).
/// A diary backup is a handful of small files, so compression is not worth the complexity
/// on the writing side; reading deflate keeps archives from other tools importable.
public enum Zip {
    public static func archive(_ entries: [ZipEntry]) -> Data {
        var output = Data()
        var central = Data()

        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            let offset = UInt32(output.count)
            let (time, date) = dosDateTime(entry.modified)

            output.appendLE(UInt32(0x0403_4B50))
            output.appendLE(UInt16(20))
            output.appendLE(UInt16(0))
            output.appendLE(UInt16(0)) // stored
            output.appendLE(time)
            output.appendLE(date)
            output.appendLE(crc)
            output.appendLE(UInt32(entry.data.count))
            output.appendLE(UInt32(entry.data.count))
            output.appendLE(UInt16(name.count))
            output.appendLE(UInt16(0))
            output.append(name)
            output.append(entry.data)

            central.appendLE(UInt32(0x0201_4B50))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(time)
            central.appendLE(date)
            central.appendLE(crc)
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(offset)
            central.append(name)
        }

        let centralOffset = UInt32(output.count)
        output.append(central)
        output.appendLE(UInt32(0x0605_4B50))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(entries.count))
        output.appendLE(UInt16(entries.count))
        output.appendLE(UInt32(central.count))
        output.appendLE(centralOffset)
        output.appendLE(UInt16(0))
        return output
    }

    public static func extract(_ archive: Data) throws -> [ZipEntry] {
        guard let eocd = findEndOfCentralDirectory(archive) else {
            throw ZipError.invalidArchive("missing end of central directory")
        }
        let entryCount = Int(archive.uint16LE(eocd + 10))
        let centralOffset = Int(archive.uint32LE(eocd + 16))

        var offset = centralOffset
        var entries: [ZipEntry] = []

        for _ in 0..<entryCount {
            guard archive.uint32LE(offset) == 0x0201_4B50 else {
                throw ZipError.invalidArchive("bad central directory signature")
            }
            let method = archive.uint16LE(offset + 10)
            let crc = archive.uint32LE(offset + 16)
            let compressedSize = Int(archive.uint32LE(offset + 20))
            let uncompressedSize = Int(archive.uint32LE(offset + 24))
            let nameLength = Int(archive.uint16LE(offset + 28))
            let extraLength = Int(archive.uint16LE(offset + 30))
            let commentLength = Int(archive.uint16LE(offset + 32))
            let localOffset = Int(archive.uint32LE(offset + 42))

            let nameStart = offset + 46
            guard nameStart + nameLength <= archive.count else {
                throw ZipError.invalidArchive("truncated name")
            }
            let name = String(decoding: archive[nameStart..<(nameStart + nameLength)], as: UTF8.self)

            guard archive.uint32LE(localOffset) == 0x0403_4B50 else {
                throw ZipError.invalidArchive("bad local header")
            }
            let localNameLength = Int(archive.uint16LE(localOffset + 26))
            let localExtraLength = Int(archive.uint16LE(localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= archive.count else {
                throw ZipError.invalidArchive("truncated payload")
            }
            let payload = archive.subdata(in: dataStart..<(dataStart + compressedSize))

            let content: Data
            switch method {
            case 0:
                content = payload
            case 8:
                content = try inflate(payload, expectedSize: uncompressedSize)
            default:
                throw ZipError.unsupported("compression method \(method)")
            }

            guard CRC32.checksum(content) == crc else {
                throw ZipError.checksumMismatch(name)
            }
            entries.append(ZipEntry(name: name, data: content))
            offset = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    // MARK: - Helpers

    private static func findEndOfCentralDirectory(_ data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let lowerBound = max(0, data.count - 65_557)
        var index = data.count - 22
        while index >= lowerBound {
            if data.uint32LE(index) == 0x0605_4B50 {
                return index
            }
            index -= 1
        }
        return nil
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        var output = Data(count: expectedSize)
        let written: Int = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                guard let destinationBase = destination.bindMemory(to: UInt8.self).baseAddress,
                      let sourceBase = source.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_decode_buffer(
                    destinationBase,
                    destination.count,
                    sourceBase,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0 else {
            throw ZipError.invalidArchive("deflate decompression failed")
        }
        return Data(output.prefix(written))
    }

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, components.year ?? 1980)
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let second = components.second ?? 0

        let time = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (time, dosDate)
    }
}

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }

    func uint16LE(_ offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func uint32LE(_ offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
