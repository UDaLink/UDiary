import Foundation
import SQLite3

public struct SQLiteError: Error, CustomStringConvertible, Sendable {
    public let code: Int32
    public let message: String
    public let sql: String?

    public var description: String {
        if let sql {
            return "SQLite error \(code): \(message) [\(sql)]"
        }
        return "SQLite error \(code): \(message)"
    }
}

public enum SQLValue: Equatable, Sendable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public var string: String? {
        if case let .text(value) = self { return value }
        return nil
    }

    public var int: Int64? {
        switch self {
        case let .integer(value): return value
        case let .real(value): return Int64(value)
        default: return nil
        }
    }

    public var double: Double? {
        switch self {
        case let .real(value): return value
        case let .integer(value): return Double(value)
        default: return nil
        }
    }

    public var data: Data? {
        if case let .blob(value) = self { return value }
        return nil
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

public struct SQLRow: Sendable {
    private let storage: [String: SQLValue]

    init(storage: [String: SQLValue]) {
        self.storage = storage
    }

    public subscript(_ key: String) -> SQLValue {
        storage[key] ?? .null
    }

    public func string(_ key: String) -> String? { self[key].string }
    public func int(_ key: String) -> Int64? { self[key].int }
    public func double(_ key: String) -> Double? { self[key].double }
    public func data(_ key: String) -> Data? { self[key].data }

    var firstValue: SQLValue? { storage.values.first }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin, deliberately small SQLite wrapper. All access goes through `read`/`write`,
/// which serialize on a recursive lock so that a transaction body can call back in.
public final class SQLiteDatabase: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()

    public init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &db, flags, nil)
        guard result == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to open database"
            if let db { sqlite3_close(db) }
            throw SQLiteError(code: result, message: message, sql: path)
        }
        handle = db
        sqlite3_extended_result_codes(db, 1)
        try executeRaw("PRAGMA journal_mode = WAL;")
        try executeRaw("PRAGMA foreign_keys = ON;")
        try executeRaw("PRAGMA synchronous = NORMAL;")
        try executeRaw("PRAGMA busy_timeout = 5000;")
    }

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }

    public func read<T>(_ body: (SQLiteExecutor) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(SQLiteExecutor(handle: handle))
    }

    public func write<T>(_ body: (SQLiteExecutor) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        let executor = SQLiteExecutor(handle: handle)
        try executor.run("BEGIN IMMEDIATE;")
        do {
            let value = try body(executor)
            try executor.run("COMMIT;")
            return value
        } catch {
            try? executor.run("ROLLBACK;")
            throw error
        }
    }

    /// Runs a multi-statement SQL script (used by migrations). `sqlite3_exec`
    /// understands trigger bodies, which `sqlite3_prepare_v2` does not.
    public func executeScript(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try executeRaw(sql)
    }

    private func executeRaw(_ sql: String) throws {
        guard let handle else {
            throw SQLiteError(code: SQLITE_MISUSE, message: "database is closed", sql: sql)
        }
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(errorPointer)
            throw SQLiteError(code: result, message: message, sql: sql)
        }
    }
}

public final class SQLiteExecutor {
    private let handle: OpaquePointer?

    init(handle: OpaquePointer?) {
        self.handle = handle
    }

    public var lastInsertRowID: Int64 {
        guard let handle else { return 0 }
        return sqlite3_last_insert_rowid(handle)
    }

    public var changes: Int {
        guard let handle else { return 0 }
        return Int(sqlite3_changes(handle))
    }

    public func run(_ sql: String, _ binds: [SQLValue] = []) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(statement, binds)
        let result = sqlite3_step(statement)
        guard result == SQLITE_DONE || result == SQLITE_ROW else {
            throw error(result, sql: sql)
        }
    }

    public func rows(_ sql: String, _ binds: [SQLValue] = []) throws -> [SQLRow] {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(statement, binds)

        var result: [SQLRow] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw error(step, sql: sql) }

            var row: [String: SQLValue] = [:]
            let count = sqlite3_column_count(statement)
            for index in 0..<count {
                guard let namePointer = sqlite3_column_name(statement, index) else { continue }
                let name = String(cString: namePointer)
                row[name] = value(statement, index: index)
            }
            result.append(SQLRow(storage: row))
        }
        return result
    }

    public func scalarInt(_ sql: String, _ binds: [SQLValue] = []) throws -> Int64 {
        try rows(sql, binds).first?.firstValue?.int ?? 0
    }

    // MARK: - Internals

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let handle else {
            throw SQLiteError(code: SQLITE_MISUSE, message: "database is closed", sql: sql)
        }
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard result == SQLITE_OK, let statement else {
            throw error(result, sql: sql)
        }
        return statement
    }

    private func bind(_ statement: OpaquePointer, _ binds: [SQLValue]) throws {
        for (offset, value) in binds.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .null:
                sqlite3_bind_null(statement, index)
            case let .integer(number):
                sqlite3_bind_int64(statement, index, number)
            case let .real(number):
                sqlite3_bind_double(statement, index, number)
            case let .text(text):
                text.withCString { pointer in
                    sqlite3_bind_text(statement, index, pointer, -1, sqliteTransient)
                }
            case let .blob(data):
                data.withUnsafeBytes { buffer in
                    sqlite3_bind_blob(statement, index, buffer.baseAddress, Int32(buffer.count), sqliteTransient)
                }
            }
        }
    }

    private func value(_ statement: OpaquePointer, index: Int32) -> SQLValue {
        switch sqlite3_column_type(statement, index) {
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(statement, index))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(statement, index))
        case SQLITE_TEXT:
            guard let pointer = sqlite3_column_text(statement, index) else { return .null }
            return .text(String(cString: pointer))
        case SQLITE_BLOB:
            guard let pointer = sqlite3_column_blob(statement, index) else { return .null }
            let count = sqlite3_column_bytes(statement, index)
            return .blob(Data(bytes: pointer, count: Int(count)))
        default:
            return .null
        }
    }

    private func error(_ code: Int32, sql: String) -> SQLiteError {
        let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
        return SQLiteError(code: code, message: message, sql: sql)
    }
}

private extension Dictionary where Key == String, Value == SQLValue {
    var first: SQLValue? { values.first }
}
