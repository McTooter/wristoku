import Foundation

// MARK: - Enums

enum MangaStatus: String, Codable, CaseIterable {
    case unknown, ongoing, completed, cancelled, hiatus

    var label: String {
        switch self {
        case .unknown: return "Unknown"
        case .ongoing: return "Ongoing"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        case .hiatus: return "Hiatus"
        }
    }

    init(tolerant raw: String?) {
        switch (raw ?? "").lowercased() {
        case "ongoing", "publishing", "releasing": self = .ongoing
        case "completed", "finished": self = .completed
        case "cancelled", "canceled", "discontinued": self = .cancelled
        case "hiatus", "on hiatus", "paused": self = .hiatus
        default: self = .unknown
        }
    }
}

enum ContentRating: String, Codable {
    case safe, suggestive, nsfw
}

/// A hint from the source about the best way to read this manga.
enum ViewerMode: String, Codable {
    case paged, webtoon, text
}

enum ReadingDirection: String, Codable, CaseIterable {
    case leftToRight, rightToLeft

    var label: String {
        switch self {
        case .leftToRight: return "Left to Right"
        case .rightToLeft: return "Right to Left"
        }
    }
}

enum TrackerStatus: String, Codable, CaseIterable {
    case planning, reading, completed, paused, dropped, repeating

    var label: String {
        switch self {
        case .planning: return "Planning"
        case .reading: return "Reading"
        case .completed: return "Completed"
        case .paused: return "Paused"
        case .dropped: return "Dropped"
        case .repeating: return "Repeating"
        }
    }
}

enum DownloadState: String, Codable {
    case queued, downloading, paused, completed, failed
}

// MARK: - Identity

enum MangaIdentity {
    static let separator = "|"

    static func make(sourceKey: String, mangaKey: String) -> String {
        sourceKey + separator + mangaKey
    }

    static func split(_ id: String) -> (sourceKey: String, mangaKey: String)? {
        guard let range = id.range(of: separator) else { return nil }
        return (String(id[..<range.lowerBound]), String(id[range.upperBound...]))
    }
}

// MARK: - Manga

struct Manga: Identifiable, Equatable {
    var sourceKey: String
    var key: String
    var title: String
    var author: String?
    var artist: String?
    var summary: String?
    var genres: [String]
    var status: MangaStatus
    var coverURL: URL?
    var coverPath: String?
    var url: URL?
    var viewer: ViewerMode
    var contentRating: ContentRating
    var lastUpdated: Date?

    var id: String { MangaIdentity.make(sourceKey: sourceKey, mangaKey: key) }

    init(sourceKey: String, key: String, title: String, author: String? = nil,
         artist: String? = nil, summary: String? = nil, genres: [String] = [],
         status: MangaStatus = .unknown, coverURL: URL? = nil, coverPath: String? = nil,
         url: URL? = nil, viewer: ViewerMode = .paged, contentRating: ContentRating = .safe,
         lastUpdated: Date? = nil) {
        self.sourceKey = sourceKey
        self.key = key
        self.title = title
        self.author = author
        self.artist = artist
        self.summary = summary
        self.genres = genres
        self.status = status
        self.coverURL = coverURL
        self.coverPath = coverPath
        self.url = url
        self.viewer = viewer
        self.contentRating = contentRating
        self.lastUpdated = lastUpdated
    }
}

// MARK: - Chapter

struct Chapter: Identifiable, Equatable {
    var mangaID: String
    var key: String
    var title: String?
    var volume: Float?
    var number: Float?
    var scanlator: String?
    var language: String
    var dateUploaded: Date?
    var sourceOrder: Int

    var id: String { mangaID + MangaIdentity.separator + key }

    init(mangaID: String, key: String, title: String? = nil, volume: Float? = nil,
         number: Float? = nil, scanlator: String? = nil, language: String = "en",
         dateUploaded: Date? = nil, sourceOrder: Int = 0) {
        self.mangaID = mangaID
        self.key = key
        self.title = title
        self.volume = volume
        self.number = number
        self.scanlator = scanlator
        self.language = language
        self.dateUploaded = dateUploaded
        self.sourceOrder = sourceOrder
    }

    var displayTitle: String {
        if let title = title, !title.isEmpty { return title }
        if let number = number {
            if number == number.rounded() { return "Chapter \(Int(number))" }
            return String(format: "Chapter %.1f", number)
        }
        return "Chapter"
    }

    var subtitle: String? {
        var parts: [String] = []
        if let volume = volume, volume > 0 {
            parts.append(volume == volume.rounded() ? "Vol. \(Int(volume))" : String(format: "Vol. %.1f", volume))
        }
        if let number = number {
            parts.append(number == number.rounded() ? "Ch. \(Int(number))" : String(format: "Ch. %.1f", number))
        }
        if let scanlator = scanlator, !scanlator.isEmpty { parts.append(scanlator) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Progress

struct MangaProgress: Equatable {
    var mangaID: String
    var lastChapterID: String?
    var lastPage: Int
    var totalPages: Int
    var updatedAt: Date
}

struct ChapterProgress: Equatable {
    var chapterID: String
    var mangaID: String
    var page: Int
    var totalPages: Int
    var completed: Bool
    var updatedAt: Date
}

// MARK: - Library

struct Category: Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    var sortKey: Int
}

struct LibraryEntry: Identifiable, Equatable {
    var manga: Manga
    var dateAdded: Date
    var lastOpened: Date?
    var favorite: Bool
    var categories: [Category]
    var unreadCount: Int
    var chapterCount: Int
    var readCount: Int
    var lastChapterID: String?
    var lastPage: Int

    var id: String { manga.id }
}

struct LibraryFilter: Equatable {
    enum Kind: String, CaseIterable {
        case all, unread, started, completed

        var label: String {
            switch self {
            case .all: return "All"
            case .unread: return "Unread"
            case .started: return "Started"
            case .completed: return "Completed"
            }
        }
    }

    enum Sort: String, CaseIterable, Codable {
        case title, dateAdded, lastOpened, lastUpdated, unread

        var label: String {
            switch self {
            case .title: return "Title"
            case .dateAdded: return "Date Added"
            case .lastOpened: return "Last Opened"
            case .lastUpdated: return "Last Updated"
            case .unread: return "Unread"
            }
        }
    }

    var kind: Kind = .all
    var sort: Sort = .lastOpened
    var ascending: Bool = false
    var categoryID: String?
    var searchText: String = ""

    var isActive: Bool {
        kind != .all || categoryID != nil || !searchText.isEmpty
    }
}

// MARK: - History

struct HistoryEntry: Identifiable, Equatable {
    var id: String
    var mangaID: String
    var chapterID: String
    var page: Int
    var totalPages: Int
    var date: Date
    // Denormalized for display; filled by the history manager.
    var mangaTitle: String
    var mangaCoverPath: String?
    var mangaCoverURL: URL?
    var chapterTitle: String?
}

struct ReadingSession: Identifiable, Equatable {
    var id: String
    var mangaID: String
    var chapterID: String
    var pagesRead: Int
    var startDate: Date
    var endDate: Date

    var duration: TimeInterval { max(0, endDate.timeIntervalSince(startDate)) }
}

struct ReadingStatistics {
    var mangaRead: Int = 0
    var chaptersRead: Int = 0
    var pagesRead: Int = 0
    var timeRead: TimeInterval = 0
    var sessions: Int = 0
}

// MARK: - Tracking

struct TrackRecord: Identifiable, Equatable {
    var mangaID: String
    var trackerID: String
    var remoteID: String?
    var remoteTitle: String?
    var status: TrackerStatus
    var lastChapterRead: Float
    var score: Float?
    var updatedAt: Date

    var id: String { mangaID + MangaIdentity.separator + trackerID }
}

// MARK: - Updates

struct MangaUpdateRecord: Identifiable, Equatable {
    var id: String
    var mangaID: String
    var chapterID: String
    var date: Date
    var seen: Bool
}

// MARK: - Source configuration

struct SourceRecord: Identifiable, Equatable {
    var key: String
    var type: String
    var name: String
    var baseURL: String?
    var username: String?
    var language: String
    var enabled: Bool
    var sortKey: Int

    var id: String { key }
}

// MARK: - Downloads

struct DownloadRecord: Identifiable, Equatable {
    var chapterID: String
    var mangaID: String
    var state: DownloadState
    var totalPages: Int
    var pagesDone: Int
    var bytes: Int64
    var error: String?
    var updatedAt: Date

    var id: String { chapterID }
    var progress: Double {
        guard totalPages > 0 else { return state == .completed ? 1 : 0 }
        return min(1, Double(pagesDone) / Double(totalPages))
    }
}

// MARK: - Chapter ordering

extension Array where Element == Chapter {
    /// Oldest-first by chapter number, falling back to the source order.
    /// Renumbers `sourceOrder` so the reader's next/previous chapter is correct
    /// regardless of the order a server returned.
    func normalizedChapterOrder() -> [Chapter] {
        let sorted = self.sorted { lhs, rhs in
            let left = lhs.number ?? Float(lhs.sourceOrder)
            let right = rhs.number ?? Float(rhs.sourceOrder)
            if left == right { return lhs.sourceOrder < rhs.sourceOrder }
            return left < right
        }
        return sorted.enumerated().map { index, chapter in
            var copy = chapter
            copy.sourceOrder = index
            return copy
        }
    }
}

// MARK: - JSON helpers

enum JSONString {
    static func encode(_ value: [String]) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let string = String(data: data, encoding: .utf8) else { return "[]" }
        return string
    }

    static func decodeArray(_ string: String?) -> [String] {
        guard let string = string, let data = string.data(using: .utf8),
              let value = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return value
    }
}
