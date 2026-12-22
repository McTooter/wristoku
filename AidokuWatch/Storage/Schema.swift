import Foundation
import SQLite3

/// Versioned database schema. Each migration bumps `PRAGMA user_version`.
enum Schema {
    static let latestVersion = 1

    static func migrate(_ database: WatchDatabase) throws {
        let version = try database.perform { connection -> Int in
            let statement = try DatabaseStatement(database: connection, sql: "PRAGMA user_version;")
            guard try statement.step() else { return 0 }
            return statement.int(0)
        }

        if version < 1 {
            try database.transaction { connection in
                for statement in v1 {
                    try execute(connection, statement)
                }
                try execute(connection, "PRAGMA user_version = 1;")
            }
        }

        // Future migrations append here:
        // if version < 2 { ... }
    }

    private static func execute(_ connection: OpaquePointer, _ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(connection, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(errorPointer)
            throw DatabaseError.stepFailed(message)
        }
    }

    /// Schema v1. Deliberately mirrors the original Aidoku entity concepts
    /// (manga, chapters, library, categories, tracks, history, updates,
    /// reading sessions, local file info) in a watch-sized SQLite store.
    private static let v1: [String] = [
        """
        CREATE TABLE IF NOT EXISTS manga(
            id TEXT PRIMARY KEY,
            source_key TEXT NOT NULL,
            manga_key TEXT NOT NULL,
            title TEXT NOT NULL,
            author TEXT,
            artist TEXT,
            summary TEXT,
            genres TEXT NOT NULL DEFAULT '[]',
            status TEXT NOT NULL DEFAULT 'unknown',
            cover_url TEXT,
            cover_path TEXT,
            url TEXT,
            viewer TEXT NOT NULL DEFAULT 'paged',
            content_rating TEXT NOT NULL DEFAULT 'safe',
            last_updated REAL,
            UNIQUE(source_key, manga_key)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS chapters(
            id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            chapter_key TEXT NOT NULL,
            title TEXT,
            volume REAL,
            number REAL,
            scanlator TEXT,
            language TEXT NOT NULL DEFAULT 'en',
            date_uploaded REAL,
            source_order INTEGER NOT NULL DEFAULT 0,
            UNIQUE(manga_id, chapter_key)
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_chapters_manga ON chapters(manga_id, source_order DESC);",
        """
        CREATE TABLE IF NOT EXISTS library(
            manga_id TEXT PRIMARY KEY,
            date_added REAL NOT NULL,
            last_opened REAL,
            favorite INTEGER NOT NULL DEFAULT 0
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS manga_progress(
            manga_id TEXT PRIMARY KEY,
            last_chapter_id TEXT,
            last_page INTEGER NOT NULL DEFAULT 0,
            total_pages INTEGER NOT NULL DEFAULT 0,
            updated_at REAL NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS chapter_progress(
            chapter_id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            page INTEGER NOT NULL DEFAULT 0,
            total_pages INTEGER NOT NULL DEFAULT 0,
            completed INTEGER NOT NULL DEFAULT 0,
            updated_at REAL NOT NULL
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_chapter_progress_manga ON chapter_progress(manga_id);",
        """
        CREATE TABLE IF NOT EXISTS categories(
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            sort_key INTEGER NOT NULL DEFAULT 0
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS manga_categories(
            manga_id TEXT NOT NULL,
            category_id TEXT NOT NULL,
            PRIMARY KEY(manga_id, category_id)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS history(
            id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            chapter_id TEXT NOT NULL,
            page INTEGER NOT NULL DEFAULT 0,
            total_pages INTEGER NOT NULL DEFAULT 0,
            date REAL NOT NULL
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_history_date ON history(date DESC);",
        """
        CREATE TABLE IF NOT EXISTS reading_sessions(
            id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            chapter_id TEXT NOT NULL,
            pages_read INTEGER NOT NULL,
            start_date REAL NOT NULL,
            end_date REAL NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS tracks(
            manga_id TEXT NOT NULL,
            tracker_id TEXT NOT NULL,
            remote_id TEXT,
            remote_title TEXT,
            status TEXT NOT NULL DEFAULT 'planning',
            last_chapter_read REAL NOT NULL DEFAULT 0,
            score REAL,
            updated_at REAL NOT NULL,
            PRIMARY KEY(manga_id, tracker_id)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS downloads(
            chapter_id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            state TEXT NOT NULL,
            total_pages INTEGER NOT NULL DEFAULT 0,
            pages_done INTEGER NOT NULL DEFAULT 0,
            bytes INTEGER NOT NULL DEFAULT 0,
            error TEXT,
            updated_at REAL NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS updates(
            id TEXT PRIMARY KEY,
            manga_id TEXT NOT NULL,
            chapter_id TEXT NOT NULL,
            date REAL NOT NULL,
            seen INTEGER NOT NULL DEFAULT 0
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_updates_date ON updates(date DESC);",
        """
        CREATE TABLE IF NOT EXISTS sources(
            key TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            name TEXT NOT NULL,
            base_url TEXT,
            username TEXT,
            language TEXT NOT NULL DEFAULT 'en',
            enabled INTEGER NOT NULL DEFAULT 1,
            sort_key INTEGER NOT NULL DEFAULT 0
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS sync_meta(
            key TEXT PRIMARY KEY,
            value TEXT
        );
        """
    ]
}
