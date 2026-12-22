import Foundation
import Combine

/// Owns tracker links (the `tracks` table) and pushes progress to services.
final class TrackerManager: ObservableObject {
    static let shared = TrackerManager()

    @Published private(set) var lastSyncMessage: String?
    private let db = WatchDatabase.shared
    private lazy var services: [TrackerID: TrackerService] = {
        [
            .aniList: AniListTracker(),
            .myAnimeList: MyAnimeListTracker(),
            .bangumi: BangumiTracker(),
            .shikimori: ShikimoriTracker()
        ]
    }()

    private init() {}

    func service(for id: TrackerID) -> TrackerService? {
        services[id]
    }

    func isLoggedIn(_ id: TrackerID) -> Bool {
        services[id]?.isLoggedIn ?? false
    }

    // MARK: - Records

    func records(mangaID: String) -> [TrackRecord] {
        (try? db.perform { connection -> [TrackRecord] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT manga_id, tracker_id, remote_id, remote_title, status,
                   last_chapter_read, score, updated_at
            FROM tracks WHERE manga_id = ?;
            """)
            statement.bind(1, mangaID)
            var records: [TrackRecord] = []
            while try statement.step() {
                records.append(TrackRecord(
                    mangaID: statement.requiredText(0),
                    trackerID: statement.requiredText(1),
                    remoteID: statement.text(2),
                    remoteTitle: statement.text(3),
                    status: TrackerStatus(rawValue: statement.requiredText(4)) ?? .planning,
                    lastChapterRead: Float(statement.double(5) ?? 0),
                    score: statement.double(6).map(Float.init),
                    updatedAt: statement.date(7) ?? Date()
                ))
            }
            return records
        }) ?? []
    }

    func record(mangaID: String, trackerID: TrackerID) -> TrackRecord? {
        records(mangaID: mangaID).first { $0.trackerID == trackerID.rawValue }
    }

    func save(_ record: TrackRecord) {
        try? db.execute("""
        INSERT INTO tracks (manga_id, tracker_id, remote_id, remote_title, status,
                            last_chapter_read, score, updated_at)
        VALUES (?,?,?,?,?,?,?,?)
        ON CONFLICT(manga_id, tracker_id) DO UPDATE SET
            remote_id = excluded.remote_id,
            remote_title = excluded.remote_title,
            status = excluded.status,
            last_chapter_read = excluded.last_chapter_read,
            score = excluded.score,
            updated_at = excluded.updated_at;
        """) {
            $0.bind(1, record.mangaID)
            $0.bind(2, record.trackerID)
            $0.bind(3, record.remoteID)
            $0.bind(4, record.remoteTitle)
            $0.bind(5, record.status.rawValue)
            $0.bind(6, Double(record.lastChapterRead))
            $0.bind(7, record.score.map { Double($0) })
            $0.bind(8, record.updatedAt)
        }
        notifyChange()
    }

    func delete(mangaID: String, trackerID: TrackerID) {
        try? db.execute("DELETE FROM tracks WHERE manga_id = ? AND tracker_id = ?;") {
            $0.bind(1, mangaID)
            $0.bind(2, trackerID.rawValue)
        }
        notifyChange()
    }

    /// SwiftUI only tolerates object change notifications on the main queue;
    /// tracker writes also happen during background sync/import.
    private func notifyChange() {
        if Thread.isMainThread {
            objectWillChange.send()
        } else {
            DispatchQueue.main.async { self.objectWillChange.send() }
        }
    }

    func allTracks() -> [TrackRecord] {
        (try? db.perform { connection -> [TrackRecord] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT manga_id, tracker_id, remote_id, remote_title, status,
                   last_chapter_read, score, updated_at
            FROM tracks ORDER BY updated_at DESC;
            """)
            var records: [TrackRecord] = []
            while try statement.step() {
                records.append(TrackRecord(
                    mangaID: statement.requiredText(0),
                    trackerID: statement.requiredText(1),
                    remoteID: statement.text(2),
                    remoteTitle: statement.text(3),
                    status: TrackerStatus(rawValue: statement.requiredText(4)) ?? .planning,
                    lastChapterRead: Float(statement.double(5) ?? 0),
                    score: statement.double(6).map(Float.init),
                    updatedAt: statement.date(7) ?? Date()
                ))
            }
            return records
        }) ?? []
    }

    func link(mangaID: String, trackerID: TrackerID, result: TrackerSearchResult,
              chapterNumber: Float) {
        let record = TrackRecord(mangaID: mangaID, trackerID: trackerID.rawValue,
                                 remoteID: result.id, remoteTitle: result.title,
                                 status: chapterNumber > 0 ? .reading : .planning,
                                 lastChapterRead: chapterNumber, score: nil, updatedAt: Date())
        save(record)
    }

    // MARK: - Sync

    /// Called by the reader when a chapter is finished.
    func chapterCompleted(mangaID: String, chapter: Chapter) {
        let chapterNumber = chapter.number ?? 0
        for record in records(mangaID: mangaID) where record.remoteID != nil {
            var updated = record
            if chapterNumber > updated.lastChapterRead {
                updated.lastChapterRead = chapterNumber
            }
            if updated.status == .planning { updated.status = .reading }
            updated.updatedAt = Date()
            save(updated)
            push(updated)
        }
    }

    func push(_ record: TrackRecord) {
        guard let trackerID = TrackerID(rawValue: record.trackerID),
              let service = services[trackerID], service.isLoggedIn else { return }
        service.update(record: record) { [weak self] result in
            switch result {
            case .success:
                self?.lastSyncMessage = "\(trackerID.name) synced."
            case .failure(let error):
                self?.lastSyncMessage = "\(trackerID.name): \(error.localizedDescription)"
            }
        }
    }

    func syncAll(mangaID: String) {
        for record in records(mangaID: mangaID) {
            push(record)
        }
    }
}
