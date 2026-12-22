import Foundation

/// Read history, sessions and statistics.
final class ReadingHistoryManager {
    static let shared = ReadingHistoryManager()
    private let db = WatchDatabase.shared

    private init() {}

    /// Upserts one row per (manga, chapter) so history is a list of chapters,
    /// newest first, matching Aidoku's history concept.
    func record(mangaID: String, chapterID: String, page: Int, totalPages: Int, date: Date = Date()) {
        let id = mangaID + MangaIdentity.separator + chapterID
        try? db.execute("""
        INSERT INTO history (id, manga_id, chapter_id, page, total_pages, date)
        VALUES (?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET
            page = excluded.page,
            total_pages = excluded.total_pages,
            date = excluded.date;
        """) {
            $0.bind(1, id)
            $0.bind(2, mangaID)
            $0.bind(3, chapterID)
            $0.bind(4, page)
            $0.bind(5, totalPages)
            $0.bind(6, date)
        }
    }

    /// Applies history from sync only when it is newer than the local row.
    func applySynced(mangaID: String, chapterID: String, page: Int, totalPages: Int, date: Date) {
        let id = mangaID + MangaIdentity.separator + chapterID
        do {
            try db.execute("""
            INSERT INTO history (id, manga_id, chapter_id, page, total_pages, date)
            VALUES (?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                page = excluded.page,
                total_pages = excluded.total_pages,
                date = excluded.date
            WHERE excluded.date > history.date;
            """) {
                $0.bind(1, id)
                $0.bind(2, mangaID)
                $0.bind(3, chapterID)
                $0.bind(4, page)
                $0.bind(5, totalPages)
                $0.bind(6, date)
            }
        } catch {
            Log.error("apply history failed: \(error.localizedDescription)")
        }
    }

    func entries(limit: Int = 100) -> [HistoryEntry] {
        (try? db.perform { connection -> [HistoryEntry] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT h.id, h.manga_id, h.chapter_id, h.page, h.total_pages, h.date,
                   m.title, m.cover_path, m.cover_url, c.title
            FROM history h
            JOIN manga m ON m.id = h.manga_id
            LEFT JOIN chapters c ON c.id = h.chapter_id
            ORDER BY h.date DESC LIMIT ?;
            """)
            statement.bind(1, limit)
            var entries: [HistoryEntry] = []
            while try statement.step() {
                entries.append(HistoryEntry(
                    id: statement.requiredText(0),
                    mangaID: statement.requiredText(1),
                    chapterID: statement.requiredText(2),
                    page: statement.int(3),
                    totalPages: statement.int(4),
                    date: statement.date(5) ?? Date(),
                    mangaTitle: statement.requiredText(6),
                    mangaCoverPath: statement.text(7),
                    mangaCoverURL: statement.text(8).flatMap(URL.init(string:)),
                    chapterTitle: statement.text(9)
                ))
            }
            return entries
        }) ?? []
    }

    /// One entry per manga, newest first.
    func recentManga(limit: Int = 6) -> [HistoryEntry] {
        var seen = Set<String>()
        var result: [HistoryEntry] = []
        for entry in entries(limit: 100) where !seen.contains(entry.mangaID) {
            seen.insert(entry.mangaID)
            result.append(entry)
            if result.count >= limit { break }
        }
        return result
    }

    func delete(entryID: String) {
        try? db.execute("DELETE FROM history WHERE id = ?;") { $0.bind(1, entryID) }
    }

    func clear() {
        try? db.execute("DELETE FROM history;")
        try? db.execute("DELETE FROM reading_sessions;")
    }

    func saveSession(_ session: ReadingSession) {
        try? db.execute("""
        INSERT OR REPLACE INTO reading_sessions (id, manga_id, chapter_id, pages_read, start_date, end_date)
        VALUES (?,?,?,?,?,?);
        """) {
            $0.bind(1, session.id)
            $0.bind(2, session.mangaID)
            $0.bind(3, session.chapterID)
            $0.bind(4, session.pagesRead)
            $0.bind(5, session.startDate)
            $0.bind(6, session.endDate)
        }
    }

    func statistics() -> ReadingStatistics {
        var stats = ReadingStatistics()
        _ = try? db.perform { connection in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT COUNT(DISTINCT manga_id), COALESCE(SUM(pages_read), 0),
                   COALESCE(SUM(end_date - start_date), 0), COUNT(*)
            FROM reading_sessions;
            """)
            if try statement.step() {
                stats.mangaRead = statement.int(0)
                stats.pagesRead = statement.int(1)
                stats.timeRead = statement.double(2) ?? 0
                stats.sessions = statement.int(3)
            }
            let completed = try DatabaseStatement(database: connection,
                sql: "SELECT COUNT(*) FROM chapter_progress WHERE completed = 1;")
            if try completed.step() { stats.chaptersRead = completed.int(0) }
        }
        return stats
    }
}
