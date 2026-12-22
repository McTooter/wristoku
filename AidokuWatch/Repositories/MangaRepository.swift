import Foundation
import SQLite3

/// Persistence for manga, chapters, library membership and reading progress.
final class MangaRepository {
    static let shared = MangaRepository()
    private let db = WatchDatabase.shared

    private init() {}

    private static let mangaColumns = """
    m.id, m.source_key, m.manga_key, m.title, m.author, m.artist, m.summary, m.genres, \
    m.status, m.cover_url, m.cover_path, m.url, m.viewer, m.content_rating, m.last_updated
    """

    // MARK: - Manga

    func save(_ manga: Manga) {
        let genres = JSONString.encode(manga.genres)
        do {
            try db.execute("""
            INSERT INTO manga (id, source_key, manga_key, title, author, artist, summary, genres,
                               status, cover_url, cover_path, url, viewer, content_rating, last_updated)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                author = excluded.author,
                artist = excluded.artist,
                summary = excluded.summary,
                genres = excluded.genres,
                status = excluded.status,
                cover_url = excluded.cover_url,
                cover_path = COALESCE(excluded.cover_path, manga.cover_path),
                url = excluded.url,
                viewer = excluded.viewer,
                content_rating = excluded.content_rating,
                last_updated = excluded.last_updated
            """) { statement in
                statement.bind(1, manga.id)
                statement.bind(2, manga.sourceKey)
                statement.bind(3, manga.key)
                statement.bind(4, manga.title)
                statement.bind(5, manga.author)
                statement.bind(6, manga.artist)
                statement.bind(7, manga.summary)
                statement.bind(8, genres)
                statement.bind(9, manga.status.rawValue)
                statement.bind(10, manga.coverURL?.absoluteString)
                statement.bind(11, manga.coverPath)
                statement.bind(12, manga.url?.absoluteString)
                statement.bind(13, manga.viewer.rawValue)
                statement.bind(14, manga.contentRating.rawValue)
                statement.bind(15, manga.lastUpdated)
            }
        } catch {
            Log.error("save manga failed: \(error.localizedDescription)")
        }
    }

    func saveAll(_ mangaList: [Manga]) {
        guard !mangaList.isEmpty else { return }
        for manga in mangaList { save(manga) }
    }

    func manga(id: String) -> Manga? {
        (try? db.perform { connection -> Manga? in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT \(Self.mangaColumns) FROM manga m WHERE m.id = ? LIMIT 1;")
            statement.bind(1, id)
            guard try statement.step() else { return nil }
            return Self.manga(from: statement)
        }) ?? nil
    }

    func manga(sourceKey: String, key: String) -> Manga? {
        manga(id: MangaIdentity.make(sourceKey: sourceKey, mangaKey: key))
    }

    func allMangaIDs() -> [String] {
        (try? db.perform { connection -> [String] in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT id FROM manga ORDER BY title COLLATE NOCASE;")
            var ids: [String] = []
            while try statement.step() { ids.append(statement.requiredText(0)) }
            return ids
        }) ?? []
    }

    func allManga() -> [Manga] {
        (try? db.perform { connection -> [Manga] in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT \(Self.mangaColumns) FROM manga m ORDER BY m.title COLLATE NOCASE;")
            var manga: [Manga] = []
            while try statement.step() {
                if let item = Self.manga(from: statement) { manga.append(item) }
            }
            return manga
        }) ?? []
    }

    func deleteManga(id: String) {
        // Remove downloaded page files first: deleting only the rows would
        // leave orphaned bytes on disk with nothing left to reference them.
        for chapter in chapters(mangaID: id) {
            DownloadStore.shared.delete(mangaID: id, chapterID: chapter.id)
        }
        let tables = ["manga", "chapters", "library", "manga_progress",
                      "chapter_progress", "manga_categories", "history",
                      "reading_sessions", "updates", "tracks", "downloads"]
        do {
            try db.transaction { connection in
                for table in tables {
                    let column = (table == "manga") ? "id" : "manga_id"
                    let statement = try DatabaseStatement(database: connection,
                        sql: "DELETE FROM \(table) WHERE \(column) = ?;")
                    statement.bind(1, id)
                    try statement.step()
                }
            }
        } catch {
            Log.error("delete manga failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Chapters

    func replaceChapters(mangaID: String, with chapters: [Chapter]) {
        do {
            try db.transaction { connection in
                let downloaded = try Self.downloadedChapterIDs(connection: connection, mangaID: mangaID)

                for chapter in chapters {
                    let statement = try DatabaseStatement(database: connection, sql: """
                    INSERT INTO chapters (id, manga_id, chapter_key, title, volume, number, scanlator, language, date_uploaded, source_order)
                    VALUES (?,?,?,?,?,?,?,?,?,?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        volume = excluded.volume,
                        number = excluded.number,
                        scanlator = excluded.scanlator,
                        language = excluded.language,
                        date_uploaded = excluded.date_uploaded,
                        source_order = excluded.source_order
                    """)
                    statement.bind(1, chapter.id)
                    statement.bind(2, chapter.mangaID)
                    statement.bind(3, chapter.key)
                    statement.bind(4, chapter.title)
                    statement.bind(5, chapter.volume.map { Double($0) })
                    statement.bind(6, chapter.number.map { Double($0) })
                    statement.bind(7, chapter.scanlator)
                    statement.bind(8, chapter.language)
                    statement.bind(9, chapter.dateUploaded)
                    statement.bind(10, chapter.sourceOrder)
                    try statement.step()
                }

                let keep = Set(chapters.map { $0.id })
                let existing = try Self.chapterIDs(connection: connection, mangaID: mangaID)
                for id in existing where !keep.contains(id) && !downloaded.contains(id) {
                    let delete = try DatabaseStatement(database: connection, sql: "DELETE FROM chapters WHERE id = ?;")
                    delete.bind(1, id)
                    try delete.step()
                    let progress = try DatabaseStatement(database: connection, sql: "DELETE FROM chapter_progress WHERE chapter_id = ?;")
                    progress.bind(1, id)
                    try progress.step()
                }
            }
        } catch {
            Log.error("replace chapters failed: \(error.localizedDescription)")
        }
    }

    private static func chapterIDs(connection: OpaquePointer, mangaID: String) throws -> [String] {
        let statement = try DatabaseStatement(database: connection, sql: "SELECT id FROM chapters WHERE manga_id = ?;")
        statement.bind(1, mangaID)
        var ids: [String] = []
        while try statement.step() { ids.append(statement.requiredText(0)) }
        return ids
    }

    /// Upserts chapters without deleting anything (used by backup import).
    func mergeChapters(mangaID: String, with chapters: [Chapter]) {
        let existing = self.chapters(mangaID: mangaID, ascending: true)
        var byID: [String: Chapter] = [:]
        for chapter in existing { byID[chapter.id] = chapter }
        for chapter in chapters { byID[chapter.id] = chapter }
        replaceChapters(mangaID: mangaID, with: Array(byID.values))
    }

    private static func downloadedChapterIDs(connection: OpaquePointer, mangaID: String) throws -> Set<String> {
        let statement = try DatabaseStatement(database: connection,
            sql: "SELECT chapter_id FROM downloads WHERE manga_id = ? AND state = 'completed';")
        statement.bind(1, mangaID)
        var ids = Set<String>()
        while try statement.step() { ids.insert(statement.requiredText(0)) }
        return ids
    }

    func chapters(mangaID: String, ascending: Bool = false) -> [Chapter] {
        (try? db.perform { connection -> [Chapter] in
            let order = ascending ? "ASC" : "DESC"
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT id, manga_id, chapter_key, title, volume, number, scanlator, language, date_uploaded, source_order
            FROM chapters WHERE manga_id = ? ORDER BY source_order \(order), id \(order);
            """)
            statement.bind(1, mangaID)
            var chapters: [Chapter] = []
            while try statement.step() {
                chapters.append(Chapter(
                    mangaID: statement.requiredText(1),
                    key: statement.requiredText(2),
                    title: statement.text(3),
                    volume: statement.double(4).map(Float.init),
                    number: statement.double(5).map(Float.init),
                    scanlator: statement.text(6),
                    language: statement.text(7) ?? "en",
                    dateUploaded: statement.date(8),
                    sourceOrder: statement.int(9)
                ))
            }
            return chapters
        }) ?? []
    }

    func chapter(id: String) -> Chapter? {
        (try? db.perform { connection -> Chapter? in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT id, manga_id, chapter_key, title, volume, number, scanlator, language, date_uploaded, source_order
            FROM chapters WHERE id = ? LIMIT 1;
            """)
            statement.bind(1, id)
            guard try statement.step() else { return nil }
            return Chapter(
                mangaID: statement.requiredText(1),
                key: statement.requiredText(2),
                title: statement.text(3),
                volume: statement.double(4).map(Float.init),
                number: statement.double(5).map(Float.init),
                scanlator: statement.text(6),
                language: statement.text(7) ?? "en",
                dateUploaded: statement.date(8),
                sourceOrder: statement.int(9)
            )
        }) ?? nil
    }

    func chapterCount(mangaID: String) -> Int {
        (try? db.perform { connection in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT COUNT(*) FROM chapters WHERE manga_id = ?;")
            statement.bind(1, mangaID)
            guard try statement.step() else { return 0 }
            return statement.int(0)
        }) ?? 0
    }

    // MARK: - Library

    func addToLibrary(mangaID: String, date: Date = Date()) {
        do {
            try db.execute("""
            INSERT INTO library (manga_id, date_added, last_opened, favorite)
            VALUES (?, ?, ?, 0)
            ON CONFLICT(manga_id) DO NOTHING;
            """) { statement in
                statement.bind(1, mangaID)
                statement.bind(2, date)
                statement.bind(3, date)
            }
        } catch {
            Log.error("add to library failed: \(error.localizedDescription)")
        }
    }

    func removeFromLibrary(mangaID: String) {
        try? db.execute("DELETE FROM library WHERE manga_id = ?;") { $0.bind(1, mangaID) }
        try? db.execute("DELETE FROM manga_categories WHERE manga_id = ?;") { $0.bind(1, mangaID) }
    }

    func isInLibrary(mangaID: String) -> Bool {
        (try? db.perform { connection in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT 1 FROM library WHERE manga_id = ? LIMIT 1;")
            statement.bind(1, mangaID)
            return try statement.step()
        }) ?? false
    }

    func libraryMangaIDs() -> [String] {
        (try? db.perform { connection in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT manga_id FROM library ORDER BY date_added DESC;")
            var ids: [String] = []
            while try statement.step() { ids.append(statement.requiredText(0)) }
            return ids
        }) ?? []
    }

    func setFavorite(mangaID: String, favorite: Bool) {
        try? db.execute("UPDATE library SET favorite = ? WHERE manga_id = ?;") {
            $0.bind(1, favorite)
            $0.bind(2, mangaID)
        }
    }

    func touchOpened(mangaID: String, date: Date = Date()) {
        try? db.execute("UPDATE library SET last_opened = ? WHERE manga_id = ?;") {
            $0.bind(1, date)
            $0.bind(2, mangaID)
        }
    }

    func touchManga(id: String, date: Date = Date()) {
        try? db.execute("UPDATE manga SET last_updated = ? WHERE id = ?;") {
            $0.bind(1, date)
            $0.bind(2, id)
        }
    }

    /// Library entries with unread counts and reading progress, then filtered and sorted.
    func libraryEntries(filter: LibraryFilter) -> [LibraryEntry] {
        let categoryMap = CategoryManager.shared.memberships()
        let raw: [LibraryEntry] = (try? db.perform { connection -> [LibraryEntry] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT \(Self.mangaColumns),
                   l.date_added, l.last_opened, l.favorite,
                   (SELECT COUNT(*) FROM chapters c WHERE c.manga_id = m.id) AS chapter_count,
                   (SELECT COUNT(*) FROM chapter_progress cp
                      JOIN chapters c2 ON cp.chapter_id = c2.id
                      WHERE c2.manga_id = m.id AND cp.completed = 1) AS read_count,
                   mp.last_chapter_id, mp.last_page
            FROM library l
            JOIN manga m ON m.id = l.manga_id
            LEFT JOIN manga_progress mp ON mp.manga_id = m.id;
            """)
            var entries: [LibraryEntry] = []
            while try statement.step() {
                guard let manga = Self.manga(from: statement) else { continue }
                let chapterCount = statement.int(18)
                let readCount = statement.int(19)
                let entry = LibraryEntry(
                    manga: manga,
                    dateAdded: statement.date(15) ?? Date.distantPast,
                    lastOpened: statement.date(16),
                    favorite: statement.bool(17),
                    categories: categoryMap[manga.id] ?? [],
                    unreadCount: max(0, chapterCount - readCount),
                    chapterCount: chapterCount,
                    readCount: readCount,
                    lastChapterID: statement.text(20),
                    lastPage: statement.int(21)
                )
                entries.append(entry)
            }
            return entries
        }) ?? []

        var result = raw
        if !filter.searchText.isEmpty {
            let query = filter.searchText.lowercased()
            result = result.filter {
                $0.manga.title.lowercased().contains(query)
                || ($0.manga.author?.lowercased().contains(query) ?? false)
            }
        }
        if let categoryID = filter.categoryID {
            result = result.filter { $0.categories.contains { $0.id == categoryID } }
        }
        switch filter.kind {
        case .all: break
        case .unread: result = result.filter { $0.unreadCount > 0 }
        case .started: result = result.filter { $0.readCount > 0 && $0.unreadCount > 0 }
        case .completed: result = result.filter { $0.chapterCount > 0 && $0.unreadCount == 0 }
        }

        let ascending = filter.ascending
        switch filter.sort {
        case .title:
            result.sort { ascending ? $0.manga.title < $1.manga.title : $0.manga.title > $1.manga.title }
        case .dateAdded:
            result.sort { ascending ? $0.dateAdded < $1.dateAdded : $0.dateAdded > $1.dateAdded }
        case .lastOpened:
            result.sort {
                let a = $0.lastOpened ?? .distantPast
                let b = $1.lastOpened ?? .distantPast
                return ascending ? a < b : a > b
            }
        case .lastUpdated:
            result.sort {
                let a = $0.manga.lastUpdated ?? .distantPast
                let b = $1.manga.lastUpdated ?? .distantPast
                return ascending ? a < b : a > b
            }
        case .unread:
            result.sort { ascending ? $0.unreadCount < $1.unreadCount : $0.unreadCount > $1.unreadCount }
        }
        return result
    }

    // MARK: - Progress

    func mangaProgress(mangaID: String) -> MangaProgress? {
        (try? db.perform { connection -> MangaProgress? in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT manga_id, last_chapter_id, last_page, total_pages, updated_at
            FROM manga_progress WHERE manga_id = ? LIMIT 1;
            """)
            statement.bind(1, mangaID)
            guard try statement.step() else { return nil }
            return MangaProgress(
                mangaID: statement.requiredText(0),
                lastChapterID: statement.text(1),
                lastPage: statement.int(2),
                totalPages: statement.int(3),
                updatedAt: statement.date(4) ?? .distantPast
            )
        }) ?? nil
    }

    func chapterProgress(chapterID: String) -> ChapterProgress? {
        (try? db.perform { connection -> ChapterProgress? in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT chapter_id, manga_id, page, total_pages, completed, updated_at
            FROM chapter_progress WHERE chapter_id = ? LIMIT 1;
            """)
            statement.bind(1, chapterID)
            guard try statement.step() else { return nil }
            return ChapterProgress(
                chapterID: statement.requiredText(0),
                mangaID: statement.requiredText(1),
                page: statement.int(2),
                totalPages: statement.int(3),
                completed: statement.bool(4),
                updatedAt: statement.date(5) ?? .distantPast
            )
        }) ?? nil
    }

    func completedChapterIDs(mangaID: String) -> Set<String> {
        (try? db.perform { connection -> Set<String> in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT chapter_id FROM chapter_progress WHERE manga_id = ? AND completed = 1;")
            statement.bind(1, mangaID)
            var ids = Set<String>()
            while try statement.step() { ids.insert(statement.requiredText(0)) }
            return ids
        }) ?? []
    }

    /// Records reading progress. Older data never overwrites newer data.
    func saveProgress(mangaID: String, chapterID: String, page: Int, totalPages: Int,
                      completed: Bool, updatedAt: Date = Date()) {
        do {
            try db.transaction { connection in
                let existingChapter = try DatabaseStatement(database: connection,
                    sql: "SELECT updated_at FROM chapter_progress WHERE chapter_id = ?;")
                existingChapter.bind(1, chapterID)
                if try existingChapter.step(),
                   let existing = existingChapter.double(0),
                   existing > updatedAt.timeIntervalSince1970 {
                    return
                }

                let chapter = try DatabaseStatement(database: connection, sql: """
                INSERT INTO chapter_progress (chapter_id, manga_id, page, total_pages, completed, updated_at)
                VALUES (?,?,?,?,?,?)
                ON CONFLICT(chapter_id) DO UPDATE SET
                    page = excluded.page,
                    total_pages = excluded.total_pages,
                    completed = MAX(chapter_progress.completed, excluded.completed),
                    updated_at = excluded.updated_at;
                """)
                chapter.bind(1, chapterID)
                chapter.bind(2, mangaID)
                chapter.bind(3, page)
                chapter.bind(4, totalPages)
                chapter.bind(5, completed)
                chapter.bind(6, updatedAt)
                try chapter.step()

                let existingManga = try DatabaseStatement(database: connection,
                    sql: "SELECT updated_at FROM manga_progress WHERE manga_id = ?;")
                existingManga.bind(1, mangaID)
                if try existingManga.step(),
                   let existing = existingManga.double(0),
                   existing > updatedAt.timeIntervalSince1970 {
                    return
                }

                let manga = try DatabaseStatement(database: connection, sql: """
                INSERT INTO manga_progress (manga_id, last_chapter_id, last_page, total_pages, updated_at)
                VALUES (?,?,?,?,?)
                ON CONFLICT(manga_id) DO UPDATE SET
                    last_chapter_id = excluded.last_chapter_id,
                    last_page = excluded.last_page,
                    total_pages = excluded.total_pages,
                    updated_at = excluded.updated_at;
                """)
                manga.bind(1, mangaID)
                manga.bind(2, chapterID)
                manga.bind(3, page)
                manga.bind(4, totalPages)
                manga.bind(5, updatedAt)
                try manga.step()
            }
        } catch {
            Log.error("save progress failed: \(error.localizedDescription)")
        }
    }

    /// Applies progress coming from sync. Returns false when local data is newer.
    @discardableResult
    func applySyncedProgress(_ progress: MangaProgress, chapterPage: Int?, chapterTotal: Int?) -> Bool {
        if let existing = mangaProgress(mangaID: progress.mangaID), existing.updatedAt > progress.updatedAt {
            return false
        }
        if let chapterID = progress.lastChapterID {
            saveProgress(mangaID: progress.mangaID, chapterID: chapterID, page: progress.lastPage,
                         totalPages: chapterTotal ?? progress.totalPages, completed: false,
                         updatedAt: progress.updatedAt)
        }
        return true
    }

    func markChapterRead(chapterID: String, mangaID: String, totalPages: Int) {
        saveProgress(mangaID: mangaID, chapterID: chapterID, page: max(0, totalPages - 1),
                     totalPages: totalPages, completed: true)
    }

    func markChapterUnread(chapterID: String) {
        try? db.execute("DELETE FROM chapter_progress WHERE chapter_id = ?;") { $0.bind(1, chapterID) }
    }

    // MARK: - Mapping

    /// All stored progress, used to build sync snapshots.
    func allMangaProgress() -> [MangaProgress] {
        (try? db.perform { connection -> [MangaProgress] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT manga_id, last_chapter_id, last_page, total_pages, updated_at FROM manga_progress;
            """)
            var progress: [MangaProgress] = []
            while try statement.step() {
                progress.append(MangaProgress(mangaID: statement.requiredText(0),
                                              lastChapterID: statement.text(1),
                                              lastPage: statement.int(2),
                                              totalPages: statement.int(3),
                                              updatedAt: statement.date(4) ?? .distantPast))
            }
            return progress
        }) ?? []
    }

    func allChapterProgress() -> [ChapterProgress] {
        (try? db.perform { connection -> [ChapterProgress] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT chapter_id, manga_id, page, total_pages, completed, updated_at FROM chapter_progress;
            """)
            var progress: [ChapterProgress] = []
            while try statement.step() {
                progress.append(ChapterProgress(chapterID: statement.requiredText(0),
                                                mangaID: statement.requiredText(1),
                                                page: statement.int(2),
                                                totalPages: statement.int(3),
                                                completed: statement.bool(4),
                                                updatedAt: statement.date(5) ?? .distantPast))
            }
            return progress
        }) ?? []
    }

    func librarySnapshot() -> [(mangaID: String, dateAdded: Date, favorite: Bool)] {
        (try? db.perform { connection -> [(mangaID: String, dateAdded: Date, favorite: Bool)] in
            let statement = try DatabaseStatement(database: connection,
                sql: "SELECT manga_id, date_added, favorite FROM library;")
            var entries: [(mangaID: String, dateAdded: Date, favorite: Bool)] = []
            while try statement.step() {
                entries.append((statement.requiredText(0),
                                statement.date(1) ?? Date(),
                                statement.bool(2)))
            }
            return entries
        }) ?? []
    }

    /// Manga with saved progress, newest first (Continue Reading).
    func continueReading(limit: Int = 5) -> [(manga: Manga, progress: MangaProgress)] {
        (try? db.perform { connection -> [(manga: Manga, progress: MangaProgress)] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT \(Self.mangaColumns), mp.last_chapter_id, mp.last_page, mp.total_pages, mp.updated_at
            FROM manga_progress mp
            JOIN manga m ON m.id = mp.manga_id
            ORDER BY mp.updated_at DESC LIMIT ?;
            """)
            statement.bind(1, limit)
            var result: [(manga: Manga, progress: MangaProgress)] = []
            while try statement.step() {
                guard let manga = Self.manga(from: statement) else { continue }
                let progress = MangaProgress(
                    mangaID: manga.id,
                    lastChapterID: statement.text(15),
                    lastPage: statement.int(16),
                    totalPages: statement.int(17),
                    updatedAt: statement.date(18) ?? Date()
                )
                result.append((manga: manga, progress: progress))
            }
            return result
        }) ?? []
    }

    static func manga(from statement: DatabaseStatement) -> Manga? {
        guard let id = statement.text(0) else { return nil }
        _ = id
        return Manga(
            sourceKey: statement.requiredText(1),
            key: statement.requiredText(2),
            title: statement.requiredText(3),
            author: statement.text(4),
            artist: statement.text(5),
            summary: statement.text(6),
            genres: JSONString.decodeArray(statement.text(7)),
            status: MangaStatus(rawValue: statement.text(8) ?? "unknown") ?? .unknown,
            coverURL: statement.text(9).flatMap(URL.init(string:)),
            coverPath: statement.text(10),
            url: statement.text(11).flatMap(URL.init(string:)),
            viewer: ViewerMode(rawValue: statement.text(12) ?? "paged") ?? .paged,
            contentRating: ContentRating(rawValue: statement.text(13) ?? "safe") ?? .safe,
            lastUpdated: statement.date(14)
        )
    }
}
