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
        cleanupOrphanedDownloads()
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

    /// Deletes download folders whose chapter no longer exists (a source
    /// refresh can replace chapters, leaving manifests with no reader).
    private func cleanupOrphanedDownloads() {
        guard !DownloadStore.shared.allManifests().isEmpty else { return }
        let chapterIDs = Set(MangaRepository.shared.allMangaIDs().flatMap { mangaID in
            MangaRepository.shared.chapters(mangaID: mangaID).map { $0.id }
        })
        let removed = DownloadStore.shared.cleanupOrphans(existingChapterIDs: chapterIDs)
        if removed > 0 {
            Log.info("Removed \(removed) orphaned download(s)")
            DownloadManager.shared.refresh()
        }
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
