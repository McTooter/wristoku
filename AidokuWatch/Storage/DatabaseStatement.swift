import Foundation
import SQLite3

enum DatabaseError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case notOpen

    var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "Could not open the database: \(message)"
        case .prepareFailed(let message): return "Database error: \(message)"
        case .stepFailed(let message): return "Database error: \(message)"
        case .notOpen: return "The database is not open."
        }
    }
}

/// A thin wrapper around a prepared SQLite statement.
///
/// Statements are short-lived and must be used from the database queue
/// (that is, inside a `WatchDatabase.perform` block).
final class DatabaseStatement {
    private let database: OpaquePointer
    private let handle: OpaquePointer

    init(database: OpaquePointer, sql: String) throws {
        self.database = database
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
        guard result == SQLITE_OK, let prepared = statement else {
            let message = String(cString: sqlite3_errmsg(database))
            if let statement = statement { sqlite3_finalize(statement) }
            throw DatabaseError.prepareFailed(message)
        }
        self.handle = prepared
    }

    deinit {
        sqlite3_finalize(handle)
    }

    @discardableResult
    func bind(_ index: Int32, _ value: String?) -> Self {
        if let value = value {
            sqlite3_bind_text(handle, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(handle, index)
        }
        return self
    }

    @discardableResult
    func bind(_ index: Int32, _ value: Int) -> Self {
        sqlite3_bind_int64(handle, index, Int64(value))
        return self
    }

    @discardableResult
    func bind(_ index: Int32, _ value: Int64) -> Self {
        sqlite3_bind_int64(handle, index, value)
        return self
    }

    @discardableResult
    func bind(_ index: Int32, _ value: Double?) -> Self {
        if let value = value {
            sqlite3_bind_double(handle, index, value)
        } else {
            sqlite3_bind_null(handle, index)
        }
        return self
    }

    @discardableResult
    func bind(_ index: Int32, _ value: Bool) -> Self {
        sqlite3_bind_int(handle, index, value ? 1 : 0)
        return self
    }

    @discardableResult
    func bind(_ index: Int32, _ value: Date?) -> Self {
        if let value = value {
            sqlite3_bind_double(handle, index, value.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(handle, index)
        }
        return self
    }

    /// Advances the statement. Returns `true` when a row is available.
    @discardableResult
    func step() throws -> Bool {
        let result = sqlite3_step(handle)
        if result == SQLITE_ROW { return true }
        if result == SQLITE_DONE { return false }
        throw DatabaseError.stepFailed(String(cString: sqlite3_errmsg(database)))
    }

    func reset() {
        sqlite3_reset(handle)
        sqlite3_clear_bindings(handle)
    }

    func text(_ index: Int32) -> String? {
        guard let value = sqlite3_column_text(handle, index) else { return nil }
        return String(cString: value)
    }

    func requiredText(_ index: Int32) -> String {
        text(index) ?? ""
    }

    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(handle, index))
    }

    func int64(_ index: Int32) -> Int64 {
        sqlite3_column_int64(handle, index)
    }

    func double(_ index: Int32) -> Double? {
        guard sqlite3_column_type(handle, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(handle, index)
    }

    func bool(_ index: Int32) -> Bool {
        sqlite3_column_int(handle, index) != 0
    }

    func date(_ index: Int32) -> Date? {
        guard let value = double(index) else { return nil }
        return Date(timeIntervalSince1970: value)
    }
}
