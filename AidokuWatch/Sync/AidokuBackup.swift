import Foundation

struct BackupImportSummary {
    var manga = 0
    var chapters = 0
    var library = 0
    var history = 0
    var categories = 0
    var tracks = 0
    var sessions = 0
    var skipped = 0

    var message: String {
        "Imported \(manga) manga, \(chapters) chapters, \(library) library entries, \(history) history rows"
            + (skipped > 0 ? ", skipped \(skipped)" : "")
    }
}

enum BackupError: Error, LocalizedError {
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let reason): return "Could not read this backup: \(reason)"
        }
    }
}

/// Imports Aidoku `.aib` backups (tolerant JSON mapping) and exports the watch
/// library as versioned JSON.
///
/// The exact `.aib` schema is not documented in the compiled IPA, so the
/// importer accepts several key spellings and ignores what it does not know.
enum AidokuBackup {
    // MARK: - Import

    static func importBackup(from url: URL,
                             completion: @escaping (Result<BackupImportSummary, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<BackupImportSummary, Error>
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                result = .success(try importSync(data: data))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                if case .success = result {
                    NotificationCenter.default.post(name: .aidokuDataChanged, object: nil)
                }
                completion(result)
            }
        }
    }

    static func importBackup(data: Data,
                             completion: @escaping (Result<BackupImportSummary, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<BackupImportSummary, Error>
            do {
                result = .success(try importSync(data: data))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                if case .success = result {
                    NotificationCenter.default.post(name: .aidokuDataChanged, object: nil)
                }
                completion(result)
            }
        }
    }

    private static func importSync(data: Data) throws -> BackupImportSummary {
        let jsonData = try jsonFromBackup(data)
        guard let root = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] else {
            throw BackupError.unreadable("The backup does not contain a JSON object.")
        }
        return importRoot(root)
    }

    /// `.aib` files are ZIP archives; plain JSON is accepted too.
    private static func jsonFromBackup(_ data: Data) throws -> Data {
        let isZip = data.count > 2 && data[data.startIndex] == 0x50 && data[data.startIndex + 1] == 0x4B
        guard isZip else { return data }

        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".zip")
        try data.write(to: temporary, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temporary) }

        let archive = try ZipArchive(url: temporary)
        let jsonEntries = archive.entries.filter {
            !$0.isDirectory && $0.name.lowercased().hasSuffix(".json")
        }.sorted { lhs, rhs in
            let left = lhs.name.lowercased().contains("backup") ? 0 : 1
            let right = rhs.name.lowercased().contains("backup") ? 0 : 1
            return left < right
        }
        for entry in jsonEntries {
            if let entryData = try? archive.data(for: entry),
               (try? JSONSerialization.jsonObject(with: entryData)) != nil {
                return entryData
            }
        }
        throw BackupError.unreadable("No JSON data found inside the archive.")
    }

    private static func importRoot(_ root: [String: Any]) -> BackupImportSummary {
        var summary = BackupImportSummary()
        let repository = MangaRepository.shared
        let categoryManager = CategoryManager.shared

        // Categories
        for item in array(root["categories"]) {
            let id = string(item, ["id", "key"]) ?? UUID().uuidString
            let name = string(item, ["name", "title"]) ?? "Category"
            let sort = int(item, ["sortKey", "sort", "order"]) ?? 0
            categoryManager.importCategory(id: id, name: name, sortKey: sort)
            summary.categories += 1
        }

        // Manga and their composed IDs
        var idMap: [String: String] = [:]
        for item in array(root["manga"]) {
            let rawID = string(item, ["id", "key"]) ?? UUID().uuidString
            var sourceKey = string(item, ["sourceKey", "sourceId", "source"])
            var mangaKey = string(item, ["mangaKey", "key"])
            if let range = rawID.range(of: MangaIdentity.separator) {
                if sourceKey == nil { sourceKey = String(rawID[..<range.lowerBound]) }
                if mangaKey == nil { mangaKey = String(rawID[range.upperBound...]) }
            }
            guard let finalSource = sourceKey ?? (mangaKey != nil ? "imported" : nil),
                  let finalKey = mangaKey else {
                summary.skipped += 1
                continue
            }
            let composed = MangaIdentity.make(sourceKey: finalSource, mangaKey: finalKey)
            idMap[rawID] = composed
            idMap[composed] = composed

            var manga = Manga(sourceKey: finalSource, key: finalKey,
                              title: string(item, ["title"]) ?? "Untitled")
            manga.author = string(item, ["author"])
            manga.artist = string(item, ["artist"])
            manga.summary = string(item, ["summary", "description", "desc"])
            manga.genres = stringArray(item["genres"] ?? item["tags"])
            manga.status = MangaStatus(tolerant: string(item, ["status"]))
            if let cover = string(item, ["coverUrl", "coverURL", "cover"]) {
                manga.coverURL = URL(string: cover)
            }
            if let url = string(item, ["url"]) { manga.url = URL(string: url) }
            if let viewer = string(item, ["viewer"]).flatMap({ ViewerMode(rawValue: $0.lowercased()) }) {
                manga.viewer = viewer
            }
            repository.save(manga)
            summary.manga += 1
        }

        // Chapters (merge, never delete existing ones)
        var chaptersByManga: [String: [Chapter]] = [:]
        for item in array(root["chapters"]) {
            let rawManga = string(item, ["mangaId", "mangaID", "mangaKey", "manga"]) ?? ""
            let mangaID = idMap[rawManga] ?? rawManga
            guard mangaID.contains(MangaIdentity.separator) else {
                summary.skipped += 1
                continue
            }
            let chapterKey = string(item, ["chapterKey", "key", "id", "chapterId"]) ?? UUID().uuidString
            let chapter = Chapter(mangaID: mangaID, key: chapterKey,
                                  title: string(item, ["title"]),
                                  volume: float(item, ["volume"]),
                                  number: float(item, ["number", "chapterNumber"]),
                                  scanlator: string(item, ["scanlator"]),
                                  language: string(item, ["lang", "language"]) ?? "en",
                                  dateUploaded: date(item, ["dateUploaded", "date", "uploadDate"]),
                                  sourceOrder: int(item, ["sourceOrder", "order"]) ?? 0)
            chaptersByManga[mangaID, default: []].append(chapter)
            summary.chapters += 1
        }
        for (mangaID, chapters) in chaptersByManga {
            repository.mergeChapters(mangaID: mangaID, with: chapters)
        }

        // Library
        for item in array(root["library"] ?? root["libraryEntries"]) {
            let raw = string(item, ["mangaId", "mangaID", "id", "manga"]) ?? ""
            let mangaID = idMap[raw] ?? raw
            guard repository.manga(id: mangaID) != nil else {
                summary.skipped += 1
                continue
            }
            repository.addToLibrary(mangaID: mangaID,
                                    date: date(item, ["dateAdded", "added", "date"]) ?? Date())
            if let favorite = item["favorite"] as? Bool {
                repository.setFavorite(mangaID: mangaID, favorite: favorite)
            }
            let categoryIDs = stringArray(item["categories"] ?? item["categoryIds"])
            if !categoryIDs.isEmpty {
                let existing = Set(categoryManager.categories(for: mangaID).map { $0.id })
                categoryManager.setCategories(existing.union(categoryIDs), for: mangaID)
            }
            summary.library += 1
        }

        // History and last position
        for item in array(root["history"]) {
            let raw = string(item, ["mangaId", "mangaID", "manga"]) ?? ""
            let mangaID = idMap[raw] ?? raw
            let rawChapter = string(item, ["chapterId", "chapterID", "chapter", "id"]) ?? ""
            let chapterID = rawChapter.contains(MangaIdentity.separator)
                ? rawChapter : mangaID + MangaIdentity.separator + rawChapter
            let page = int(item, ["page", "progress", "lastPage"]) ?? 0
            let total = int(item, ["totalPages", "pages"]) ?? 0
            let when = date(item, ["date", "lastRead", "updatedAt"]) ?? Date()
            ReadingHistoryManager.shared.applySynced(mangaID: mangaID, chapterID: chapterID,
                                                     page: page, totalPages: total, date: when)
            if page > 0 || total > 0 {
                repository.saveProgress(mangaID: mangaID, chapterID: chapterID, page: page,
                                        totalPages: total, completed: false, updatedAt: when)
            }
            summary.history += 1
        }

        // Explicit per-chapter and per-manga progress (our own exports).
        for item in array(root["chapterProgress"]) {
            let chapterID = string(item, ["chapterId", "chapterID", "id"]) ?? ""
            var mangaID = idMap[string(item, ["mangaId", "mangaID"]) ?? ""]
                ?? (string(item, ["mangaId", "mangaID"]) ?? "")
            if mangaID.isEmpty, let range = chapterID.range(of: MangaIdentity.separator) {
                mangaID = String(chapterID[..<range.lowerBound])
            }
            guard !chapterID.isEmpty, !mangaID.isEmpty else { continue }
            repository.saveProgress(mangaID: mangaID, chapterID: chapterID,
                                    page: int(item, ["page"]) ?? 0,
                                    totalPages: int(item, ["totalPages"]) ?? 0,
                                    completed: (item["completed"] as? Bool) ?? false,
                                    updatedAt: date(item, ["updatedAt"]) ?? Date())
        }

        for item in array(root["progress"]) {
            var mangaID = idMap[string(item, ["mangaId", "mangaID"]) ?? ""]
                ?? (string(item, ["mangaId", "mangaID"]) ?? "")
            let chapterID = string(item, ["lastChapterId", "lastChapterID"]) ?? ""
            if mangaID.isEmpty, let range = chapterID.range(of: MangaIdentity.separator) {
                mangaID = String(chapterID[..<range.lowerBound])
            }
            guard !mangaID.isEmpty, !chapterID.isEmpty else { continue }
            repository.saveProgress(mangaID: mangaID, chapterID: chapterID,
                                    page: int(item, ["lastPage", "page"]) ?? 0,
                                    totalPages: int(item, ["totalPages"]) ?? 0,
                                    completed: false,
                                    updatedAt: date(item, ["updatedAt"]) ?? Date())
        }

        // Reading sessions
        for item in array(root["readingSessions"]) {
            let raw = string(item, ["mangaId", "mangaID", "manga"]) ?? ""
            let mangaID = idMap[raw] ?? raw
            let session = ReadingSession(
                id: string(item, ["id"]) ?? UUID().uuidString,
                mangaID: mangaID,
                chapterID: string(item, ["chapterId", "chapterID"]) ?? "",
                pagesRead: int(item, ["pagesRead", "pages"]) ?? 0,
                startDate: date(item, ["startDate", "start"]) ?? Date(),
                endDate: date(item, ["endDate", "end"]) ?? Date()
            )
            ReadingHistoryManager.shared.saveSession(session)
            summary.sessions += 1
        }

        // Tracker links
        for item in array(root["tracking"] ?? root["tracks"]) {
            let raw = string(item, ["mangaId", "mangaID", "manga"]) ?? ""
            let mangaID = idMap[raw] ?? raw
            let trackerID = string(item, ["trackerId", "trackerID", "tracker"]) ?? "aniList"
            let record = TrackRecord(
                mangaID: mangaID,
                trackerID: trackerID,
                remoteID: string(item, ["remoteId", "remoteID", "id"]),
                remoteTitle: string(item, ["remoteTitle", "title"]),
                status: TrackerStatus(rawValue: string(item, ["status"]) ?? "planning") ?? .planning,
                lastChapterRead: float(item, ["lastChapterRead", "progress"]) ?? 0,
                score: float(item, ["score"]),
                updatedAt: date(item, ["updatedAt", "date"]) ?? Date()
            )
            TrackerManager.shared.save(record)
            summary.tracks += 1
        }

        // Updates feed
        for item in array(root["updates"]) {
            let raw = string(item, ["mangaId", "mangaID", "manga"]) ?? ""
            let mangaID = idMap[raw] ?? raw
            let rawChapter = string(item, ["chapterId", "chapterID", "chapter"]) ?? ""
            guard !mangaID.isEmpty, !rawChapter.isEmpty else { continue }
            let chapterID = rawChapter.contains(MangaIdentity.separator)
                ? rawChapter : mangaID + MangaIdentity.separator + rawChapter
            UpdateManager.shared.record(mangaID: mangaID, chapterID: chapterID,
                                        date: date(item, ["date", "updatedAt"]) ?? Date())
        }

        Log.info(summary.message)
        return summary
    }

    // MARK: - Export

    /// Writes a versioned JSON backup of the watch library into Backups/.
    static func exportJSON() -> URL? {
        let repository = MangaRepository.shared
        let manga = repository.allManga()
        let libraryRows = repository.librarySnapshot()
        let libraryMap = Dictionary(uniqueKeysWithValues: libraryRows.map { ($0.mangaID, $0) })
        let memberships = CategoryManager.shared.memberships()

        var root: [String: Any] = [
            "version": 1,
            "app": "AidokuWatch",
            "date": isoString(Date())
        ]

        root["manga"] = manga.map { item -> [String: Any] in
            [
                "id": item.id, "sourceKey": item.sourceKey, "key": item.key,
                "title": item.title, "author": jsonValue(item.author), "artist": jsonValue(item.artist),
                "summary": jsonValue(item.summary), "genres": item.genres,
                "status": item.status.rawValue, "coverUrl": jsonValue(item.coverURL?.absoluteString),
                "url": jsonValue(item.url?.absoluteString), "viewer": item.viewer.rawValue
            ]
        }

        var chapters: [[String: Any]] = []
        for item in manga {
            for chapter in repository.chapters(mangaID: item.id, ascending: true) {
                chapters.append([
                    "mangaId": item.id, "id": chapter.id, "chapterKey": chapter.key,
                    "title": jsonValue(chapter.title), "volume": jsonValue(chapter.volume.map { Double($0) }),
                    "number": jsonValue(chapter.number.map { Double($0) }), "scanlator": jsonValue(chapter.scanlator),
                    "lang": chapter.language,
                    "dateUploaded": jsonValue(chapter.dateUploaded.map { isoString($0) }),
                    "sourceOrder": chapter.sourceOrder
                ])
            }
        }
        root["chapters"] = chapters

        root["library"] = libraryRows.map { row -> [String: Any] in
            ["mangaId": row.mangaID, "dateAdded": isoString(row.dateAdded),
             "favorite": row.favorite,
             "categories": memberships[row.mangaID]?.map { $0.id } ?? []]
        }
        root["categories"] = CategoryManager.shared.all().map {
            ["id": $0.id, "name": $0.name, "sortKey": $0.sortKey]
        }
        root["progress"] = repository.allMangaProgress().map {
            ["mangaId": $0.mangaID, "lastChapterId": jsonValue($0.lastChapterID),
             "lastPage": $0.lastPage, "totalPages": $0.totalPages,
             "updatedAt": isoString($0.updatedAt)]
        }
        root["chapterProgress"] = repository.allChapterProgress().map {
            ["chapterId": $0.chapterID, "mangaId": $0.mangaID, "page": $0.page,
             "totalPages": $0.totalPages, "completed": $0.completed,
             "updatedAt": isoString($0.updatedAt)]
        }
        root["history"] = ReadingHistoryManager.shared.entries(limit: 10_000).map {
            ["mangaId": $0.mangaID, "chapterId": $0.chapterID, "page": $0.page,
             "totalPages": $0.totalPages, "date": isoString($0.date)]
        }
        root["tracks"] = TrackerManager.shared.allTracks().map {
            ["mangaId": $0.mangaID, "trackerId": $0.trackerID, "remoteId": jsonValue($0.remoteID),
             "remoteTitle": jsonValue($0.remoteTitle), "status": $0.status.rawValue,
             "lastChapterRead": Double($0.lastChapterRead), "score": jsonValue($0.score.map { Double($0) }),
             "updatedAt": isoString($0.updatedAt)]
        }
        if let settingsData = try? JSONEncoder().encode(SettingsManager.shared.settings),
           let settingsObject = try? JSONSerialization.jsonObject(with: settingsData) {
            root["settings"] = settingsObject
        }

        guard JSONSerialization.isValidJSONObject(root),
              let data = try? JSONSerialization.data(withJSONObject: root,
                                                     options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "AidokuWatch-\(formatter.string(from: Date())).json"
        let url = FileStore.backupsDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            Log.error("backup export failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Tolerant value extraction

    private static func array(_ value: Any?) -> [[String: Any]] {
        if let array = value as? [[String: Any]] { return array }
        if let dictionary = value as? [String: Any] {
            return dictionary.compactMap { key, value -> [String: Any]? in
                guard var item = value as? [String: Any] else { return nil }
                if item["id"] == nil { item["id"] = key }
                return item
            }
        }
        return []
    }

    private static func string(_ dictionary: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = dictionary[key] as? String, !value.isEmpty { return value }
            if let value = dictionary[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    private static func int(_ dictionary: [String: Any], _ keys: [String]) -> Int? {
        for key in keys {
            if let value = dictionary[key] as? Int { return value }
            if let value = dictionary[key] as? Double { return Int(value) }
            if let value = dictionary[key] as? String, let number = Int(value) { return number }
        }
        return nil
    }

    private static func float(_ dictionary: [String: Any], _ keys: [String]) -> Float? {
        for key in keys {
            if let value = dictionary[key] as? Double { return Float(value) }
            if let value = dictionary[key] as? Int { return Float(value) }
            if let value = dictionary[key] as? String, let number = Float(value) { return number }
        }
        return nil
    }

    private static func date(_ dictionary: [String: Any], _ keys: [String]) -> Date? {
        for key in keys {
            let value = dictionary[key]
            if let number = value as? Double { return date(fromTimestamp: number) }
            if let number = value as? Int { return date(fromTimestamp: Double(number)) }
            if let string = value as? String {
                if let date = isoDate(string) { return date }
                if let number = Double(string) { return date(fromTimestamp: number) }
            }
        }
        return nil
    }

    private static func stringArray(_ value: Any?) -> [String] {
        if let array = value as? [String] { return array }
        if let array = value as? [[String: Any]] {
            return array.compactMap {
                ($0["title"] as? String) ?? ($0["name"] as? String) ?? ($0["key"] as? String) ?? ($0["id"] as? String)
            }
        }
        if let string = value as? String {
            return string.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty }
        }
        return []
    }

    /// Aidoku's Core Data/JSON dates may be Unix (1970) or reference (2001) timestamps.
    private static func date(fromTimestamp value: Double) -> Date {
        if value > 1_000_000_000 {
            return Date(timeIntervalSince1970: value)
        }
        return Date(timeIntervalSinceReferenceDate: value)
    }

    private static func isoDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) { return date }
        let simple = DateFormatter()
        simple.dateFormat = "yyyy-MM-dd"
        return simple.date(from: string)
    }

    private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// JSON has no optionals: nil becomes null instead of an invalid `Optional.none`.
    private static func jsonValue(_ value: Any?) -> Any {
        guard let value = value else { return NSNull() }
        return value
    }
}
