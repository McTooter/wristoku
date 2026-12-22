import Foundation

/// New-chapter update records, mirroring Aidoku's MangaUpdateObject.
final class UpdateManager {
    static let shared = UpdateManager()
    private let db = WatchDatabase.shared

    private init() {}

    func record(mangaID: String, chapterID: String, date: Date) {
        let id = mangaID + MangaIdentity.separator + chapterID
        try? db.execute("""
        INSERT OR IGNORE INTO updates (id, manga_id, chapter_id, date, seen) VALUES (?,?,?,?,0);
        """) {
            $0.bind(1, id)
            $0.bind(2, mangaID)
            $0.bind(3, chapterID)
            $0.bind(4, date)
        }
    }

    func unseen(limit: Int = 30) -> [MangaUpdateRecord] {
        records(sql: "SELECT id, manga_id, chapter_id, date, seen FROM updates WHERE seen = 0 ORDER BY date DESC LIMIT ?;",
                limit: limit)
    }

    func all(limit: Int = 30) -> [MangaUpdateRecord] {
        records(sql: "SELECT id, manga_id, chapter_id, date, seen FROM updates ORDER BY date DESC LIMIT ?;",
                limit: limit)
    }

    private func records(sql: String, limit: Int) -> [MangaUpdateRecord] {
        (try? db.perform { connection -> [MangaUpdateRecord] in
            let statement = try DatabaseStatement(database: connection, sql: sql)
            statement.bind(1, limit)
            var records: [MangaUpdateRecord] = []
            while try statement.step() {
                records.append(MangaUpdateRecord(
                    id: statement.requiredText(0),
                    mangaID: statement.requiredText(1),
                    chapterID: statement.requiredText(2),
                    date: statement.date(3) ?? Date(),
                    seen: statement.bool(4)
                ))
            }
            return records
        }) ?? []
    }

    func markSeen(mangaID: String) {
        try? db.execute("UPDATE updates SET seen = 1 WHERE manga_id = ?;") { $0.bind(1, mangaID) }
    }

    func markSeen(id: String) {
        try? db.execute("UPDATE updates SET seen = 1 WHERE id = ?;") { $0.bind(1, id) }
    }

    func markAllSeen() {
        try? db.execute("UPDATE updates SET seen = 1;")
    }

    func unseenCount() -> Int {
        (try? db.perform { connection in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT COUNT(*) FROM updates WHERE seen = 0;")
            guard try statement.step() else { return 0 }
            return statement.int(0)
        }) ?? 0
    }

    func clear() {
        try? db.execute("DELETE FROM updates;")
    }
}
