import Foundation

enum AppearanceMode: String, Codable, CaseIterable {
    case system, dark, light

    var label: String {
        switch self {
        case .system: return "System"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }
}

enum ReaderLayout: String, Codable, CaseIterable {
    case paged, webtoon, text

    var label: String {
        switch self {
        case .paged: return "Paged"
        case .webtoon: return "Vertical"
        case .text: return "Text"
        }
    }
}

enum ImageScaleMode: String, Codable, CaseIterable {
    case fitWidth, fitScreen, original

    var label: String {
        switch self {
        case .fitWidth: return "Fit Width"
        case .fitScreen: return "Fit Screen"
        case .original: return "Fill Screen"
        }
    }
}

enum DownloadQuality: String, Codable, CaseIterable {
    case original, downsampled

    var label: String {
        switch self {
        case .original: return "Original"
        case .downsampled: return "Watch Optimized"
        }
    }
}

/// Everything the user can change. Persisted as JSON in UserDefaults.
struct AppSettings: Codable, Equatable {
    var appearance: AppearanceMode = .system

    // Reader
    var readerLayout: ReaderLayout = .paged
    var readingDirection: ReadingDirection = .leftToRight
    var imageScaleMode: ImageScaleMode = .fitWidth
    var doubleTapZoom: Bool = true
    var animatePageTransitions: Bool = true
    var tapZonesInverted: Bool = false
    var showPageNumber: Bool = true
    var autoScrollSpeed: Double = 30
    var hapticsEnabled: Bool = true
    var chapterSortAscending: Bool = false

    // Downloads
    var downloadQuality: DownloadQuality = .original
    var maxConcurrentDownloads: Int = 1
    var autoCleanupDownloads: Bool = false
    var deleteDownloadAfterReading: Bool = false
    var storageReserveMB: Int = 200
    var pageCacheLimitMB: Int = 64

    // Notifications
    var notificationsEnabled: Bool = true
    var newChapterNotifications: Bool = true
    var downloadNotifications: Bool = true
    var readingReminderEnabled: Bool = false
    var readingReminderHour: Int = 20
    var updateCheckIntervalHours: Int = 6

    // Sync & trackers
    var syncEnabled: Bool = true
    var trackerSyncEnabled: Bool = true

    // Library
    var librarySort: LibraryFilter.Sort = .lastOpened
    var librarySortAscending: Bool = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case appearance
        case readerLayout, readingDirection, imageScaleMode, doubleTapZoom, animatePageTransitions
        case tapZonesInverted, showPageNumber, autoScrollSpeed, hapticsEnabled, chapterSortAscending
        case downloadQuality, maxConcurrentDownloads, autoCleanupDownloads, deleteDownloadAfterReading
        case storageReserveMB, pageCacheLimitMB
        case notificationsEnabled, newChapterNotifications, downloadNotifications
        case readingReminderEnabled, readingReminderHour, updateCheckIntervalHours
        case syncEnabled, trackerSyncEnabled
        case librarySort, librarySortAscending
    }

    // Tolerant decoding so a new release can add settings without wiping old ones.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        appearance = value(.appearance, .system)
        readerLayout = value(.readerLayout, .paged)
        readingDirection = value(.readingDirection, .leftToRight)
        imageScaleMode = value(.imageScaleMode, .fitWidth)
        doubleTapZoom = value(.doubleTapZoom, true)
        animatePageTransitions = value(.animatePageTransitions, true)
        tapZonesInverted = value(.tapZonesInverted, false)
        showPageNumber = value(.showPageNumber, true)
        autoScrollSpeed = value(.autoScrollSpeed, 30)
        hapticsEnabled = value(.hapticsEnabled, true)
        chapterSortAscending = value(.chapterSortAscending, false)
        downloadQuality = value(.downloadQuality, .original)
        maxConcurrentDownloads = value(.maxConcurrentDownloads, 1)
        autoCleanupDownloads = value(.autoCleanupDownloads, false)
        deleteDownloadAfterReading = value(.deleteDownloadAfterReading, false)
        storageReserveMB = value(.storageReserveMB, 200)
        pageCacheLimitMB = value(.pageCacheLimitMB, 64)
        notificationsEnabled = value(.notificationsEnabled, true)
        newChapterNotifications = value(.newChapterNotifications, true)
        downloadNotifications = value(.downloadNotifications, true)
        readingReminderEnabled = value(.readingReminderEnabled, false)
        readingReminderHour = value(.readingReminderHour, 20)
        updateCheckIntervalHours = value(.updateCheckIntervalHours, 6)
        syncEnabled = value(.syncEnabled, true)
        trackerSyncEnabled = value(.trackerSyncEnabled, true)
        librarySort = value(.librarySort, .lastOpened)
        librarySortAscending = value(.librarySortAscending, false)
    }

    var cacheLimitBytes: Int64 { Int64(pageCacheLimitMB) * 1_000_000 }
    var reserveBytes: Int64 { Int64(storageReserveMB) * 1_000_000 }
}
