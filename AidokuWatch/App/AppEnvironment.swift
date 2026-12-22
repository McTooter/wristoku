import Foundation

/// One-time app startup and the work that may run in the background.
final class AppEnvironment {
    static let shared = AppEnvironment()

    private(set) var isBootstrapped = false

    private init() {}

    func bootstrap() {
        guard !isBootstrapped else { return }
        isBootstrapped = true

        do {
            try WatchDatabase.shared.start()
        } catch {
            Log.error("database start failed: \(error.localizedDescription)")
        }

        CategoryManager.shared.ensureDefaultCategory()
        SourceManager.shared.refresh()
        SourceManager.shared.ensureLocalSource()
        DownloadManager.shared.prepareAfterLaunch()
        if SettingsManager.shared.settings.autoCleanupDownloads {
            DownloadManager.shared.cleanupCompleted()
        }
        ImageCacheManager.shared.trimDiskCache()
        SyncManager.shared.start()
        NotificationManager.shared.requestAuthorizationIfNeeded()
        NotificationManager.shared.scheduleReadingReminder(
            hour: SettingsManager.shared.settings.readingReminderHour)
        BackgroundRefresh.scheduleNext(
            intervalHours: SettingsManager.shared.settings.updateCheckIntervalHours)
    }

    /// Refreshes up to three library entries, then calls completion.
    func handleBackgroundRefresh(completion: @escaping () -> Void) {
        bootstrap()
        let entries = MangaRepository.shared.libraryEntries(
            filter: LibraryFilter(kind: .unread, sort: .lastOpened, ascending: false)
        ).prefix(3)

        let group = DispatchGroup()
        var didStart = false
        for entry in entries {
            guard let source = SourceManager.shared.source(for: entry.manga.sourceKey) else { continue }
            didStart = true
            group.enter()
            ChapterManager.shared.fetch(manga: entry.manga, source: source) { _ in
                group.leave()
            }
        }
        if didStart {
            group.notify(queue: .main) { completion() }
        } else {
            completion()
        }
    }
}
