import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

public enum SQLValue: Sendable { case text(String), int(Int), null }

/// A SQLite connection. Calls from different threads take turns.
public final class Database: @unchecked Sendable {
    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private let lock = NSRecursiveLock()
    public let url: URL

    public init(_ url: URL, readOnly: Bool = false) throws {
        self.url = url
        let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
            let error = self.error()
            sqlite3_close_v2(handle)
            throw error
        }
        sqlite3_busy_timeout(handle, 5000)
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close_v2(handle)
    }

    private func error() -> APIError {
        APIError("Database error: " + (handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"))
    }

    public func run(_ sql: String, _ values: [SQLValue] = []) throws {
        _ = try rows(sql, values) { _ in }
    }

    public func script(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    public struct Row {
        let statement: OpaquePointer
        public func text(_ i: Int32) -> String? {
            // The length matters: old messages can hold NUL characters
            guard let bytes = sqlite3_column_text(statement, i) else { return nil }
            return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, i))), as: UTF8.self)
        }
        public func string(_ i: Int32) -> String { text(i) ?? "" }
        public func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(statement, i)) }
    }

    public func rows<T>(_ sql: String, _ values: [SQLValue] = [], _ read: (Row) throws -> T) throws -> [T] {
        lock.lock()
        defer { lock.unlock() }
        // A statement in use by an outer call is taken out of the store, so the inner one gets its own
        var statement = statements.removeValue(forKey: sql)
        if statement == nil {
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw error() }
        }
        guard let statement else { throw error() }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            if let other = statements.updateValue(statement, forKey: sql) { sqlite3_finalize(other) }
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), transient)
            case .int(let number): sqlite3_bind_int64(statement, index, Int64(number))
            case .null: sqlite3_bind_null(statement, index)
            }
        }
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(try read(Row(statement: statement)))
            case SQLITE_DONE: return result
            default: throw error()
            }
        }
    }

    public func transaction<T>(_ work: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        try script("SAVEPOINT work")
        do {
            let result = try work()
            try script("RELEASE work")
            return result
        } catch {
            try? script("ROLLBACK TO work; RELEASE work")
            throw error
        }
    }

    /// Prepared statements hold locks that DETACH and VACUUM refuse
    func releaseStatements() {
        lock.lock()
        defer { lock.unlock() }
        for statement in statements.values { sqlite3_finalize(statement) }
        statements = [:]
    }

    func columns(of table: String, in schema: String = "main") throws -> [String] {
        try rows("PRAGMA \(schema).table_info(`\(table)`)") { $0.string(1) }
    }
}

extension Optional where Wrapped == String {
    var sql: SQLValue { map(SQLValue.text) ?? .null }
}
