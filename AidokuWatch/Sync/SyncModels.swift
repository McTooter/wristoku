import Foundation

/// Wire format for iPhone <-> Watch sync. Versioned and fully optional so that
/// partial updates (progress only) and future fields stay compatible.
struct SyncEnvelope: Codable {
    var protocolVersion: Int = 1
    var sentAt: Date = Date()
    var device: String = "Apple Watch"
    var message: String? = nil

    var mangaProgress: [SyncMangaProgress]? = nil
    var chapterProgress: [SyncChapterProgress]? = nil
    var library: [SyncLibraryEntry]? = nil
    var history: [SyncHistory]? = nil
    var tracks: [SyncTrack]? = nil
    var settings: SyncSettings? = nil

    /// Encoded as JSON under this key in WatchConnectivity dictionaries.
    static let payloadKey = "aidokuSyncPayload"

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data) -> SyncEnvelope? {
        try? JSONDecoder().decode(SyncEnvelope.self, from: data)
    }
}

struct SyncMangaProgress: Codable {
    var mangaID: String
    var lastChapterID: String?
    var lastPage: Int
    var totalPages: Int
    var updatedAt: Date
}

struct SyncChapterProgress: Codable {
    var chapterID: String
    var mangaID: String
    var page: Int
    var totalPages: Int
    var completed: Bool
    var updatedAt: Date
}

struct SyncLibraryEntry: Codable {
    var mangaID: String
    var dateAdded: Date
    var favorite: Bool
    var categories: [String]
}

struct SyncHistory: Codable {
    var mangaID: String
    var chapterID: String
    var page: Int
    var totalPages: Int
    var date: Date
}

struct SyncTrack: Codable {
    var mangaID: String
    var trackerID: String
    var remoteID: String?
    var remoteTitle: String?
    var status: String
    var lastChapterRead: Float
    var score: Float?
    var updatedAt: Date
}

struct SyncSettings: Codable {
    var json: String
    var updatedAt: Date
}

extension Notification.Name {
    /// Posted after sync/import changes stored data, so open screens refresh.
    static let aidokuDataChanged = Notification.Name("app.aidoku.watch.dataChanged")
}
