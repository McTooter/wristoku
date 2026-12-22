import Foundation
import SQLite3

let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// The single SQLite connection used by the watch app.
///
/// All access is serialized on one queue. Reads from the main thread are
/// synchronous but deliberately small; anything heavy uses `performAsync`.
final class WatchDatabase {
    static let shared = WatchDatabase()

    private let queue = DispatchQueue(label: "app.aidoku.watch.database", qos: .utility)
    private let queueKey = DispatchSpecificKey<Bool>()
    private var handle: OpaquePointer?
    private var started = false

    private init() {
        queue.setSpecific(key: queueKey, value: true)
    }

    var databasePath: String { FileStore.databaseURL.path }

    func start() throws {
        try queue.sync {
            guard !started else { return }
            try FileStore.prepareDirectories()
            var connection: OpaquePointer?
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
            guard sqlite3_open_v2(databasePath, &connection, flags, nil) == SQLITE_OK,
                  let connection = connection else {
                let message = connection.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
                if let connection = connection { sqlite3_close(connection) }
                throw DatabaseError.openFailed(message)
            }
            handle = connection
            started = true
            sqlite3_busy_timeout(connection, 3000)
            try _execute("PRAGMA journal_mode=WAL;")
            try _execute("PRAGMA synchronous=NORMAL;")
            try _execute("PRAGMA foreign_keys=OFF;")
            try Schema.migrate(self)
        }
    }

    private func currentHandle() throws -> OpaquePointer {
        guard let handle = handle else { throw DatabaseError.notOpen }
        return handle
    }

    /// Runs a block on the database queue. Re-entrant: if already on the queue,
    /// the block runs inline instead of deadlocking.
    @discardableResult
    func perform<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        if DispatchQueue.getSpecific(key: queueKey) == true {
            return try block(try currentHandle())
        }
        return try queue.sync {
            return try block(try currentHandle())
        }
    }

    /// Fire-and-forget write work. Errors are logged, never silently swallowed
    /// at the call site of a database write.
    func performAsync(_ block: @escaping (OpaquePointer) throws -> Void) {
        queue.async { [weak self] in
            guard let self = self, let handle = self.handle else { return }
            do {
                try block(handle)
            } catch {
                Log.error("Database async work failed: \(error.localizedDescription)")
            }
        }
    }

    private func _execute(_ sql: String) throws {
        let connection = try currentHandle()
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(connection, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(connection))
            sqlite3_free(errorPointer)
            throw DatabaseError.stepFailed(message)
        }
    }

    func execute(_ sql: String) throws {
        try perform { _ in try self._execute(sql) }
    }

    func execute(_ sql: String, bind: (DatabaseStatement) -> Void) throws {
        try perform { connection in
            let statement = try DatabaseStatement(database: connection, sql: sql)
            bind(statement)
            try statement.step()
        }
    }

    func scalarInt(_ sql: String) throws -> Int {
        try perform { connection in
            let statement = try DatabaseStatement(database: connection, sql: sql)
            guard try statement.step() else { return 0 }
            return statement.int(0)
        }
    }

    func scalarDouble(_ sql: String) throws -> Double? {
        try perform { connection in
            let statement = try DatabaseStatement(database: connection, sql: sql)
            guard try statement.step() else { return nil }
            return statement.double(0)
        }
    }

    /// Runs a transaction. Rolls back on any thrown error.
    func transaction(_ block: (OpaquePointer) throws -> Void) throws {
        try perform { connection in
            try self._execute("BEGIN IMMEDIATE;")
            do {
                try block(connection)
                try self._execute("COMMIT;")
            } catch {
                try? self._execute("ROLLBACK;")
                throw error
            }
        }
    }

    func checkpoint() {
        try? execute("PRAGMA wal_checkpoint(TRUNCATE);")
    }

    var databaseSize: Int64 {
        let path = databasePath
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        var size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        for suffix in ["-wal", "-shm"] {
            if let attr = try? FileManager.default.attributesOfItem(atPath: path + suffix) {
                size += (attr[.size] as? NSNumber)?.int64Value ?? 0
            }
        }
        return size
    }
}
