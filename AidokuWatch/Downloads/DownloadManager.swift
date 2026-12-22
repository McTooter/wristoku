import Foundation
import Combine

/// Queued, storage-aware chapter downloads with pause/resume.
/// All state transitions happen on the main queue; file/network work is off-main.
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var records: [DownloadRecord] = []

    private final class Job {
        let manga: Manga
        let chapter: Chapter
        var pages: [ChapterPage] = []
        var nextIndex = 0
        var bytes: Int64 = 0
        var started = false
        var paused = false
        var cancelled = false
        var retries = 0
        var loadGeneration = 0
        var task: URLSessionDataTask?
        var archive: ZipArchive?
        var archiveURL: URL?

        init(manga: Manga, chapter: Chapter) {
            self.manga = manga
            self.chapter = chapter
        }
    }

    private let db = WatchDatabase.shared
    private let store = DownloadStore.shared
    private let fileQueue = DispatchQueue(label: "app.aidoku.downloads.files", qos: .utility)
    private var jobs: [String: Job] = [:]
    private var queue: [String] = []

    private init() {
        recoverState()
        refresh()
    }

    /// Called after the database is open; safe to call more than once.
    func prepareAfterLaunch() {
        recoverState()
        refresh()
    }

    // MARK: - Database

    private func recoverState() {
        // Jobs do not survive a relaunch; anything unfinished becomes resumable.
        try? db.execute("UPDATE downloads SET state = 'paused' WHERE state IN ('downloading', 'queued');")
    }

    func refresh() {
        records = (try? db.perform { connection -> [DownloadRecord] in
            let statement = try DatabaseStatement(database: connection, sql: """
            SELECT chapter_id, manga_id, state, total_pages, pages_done, bytes, error, updated_at
            FROM downloads ORDER BY updated_at DESC;
            """)
            var records: [DownloadRecord] = []
            while try statement.step() {
                records.append(DownloadRecord(
                    chapterID: statement.requiredText(0),
                    mangaID: statement.requiredText(1),
                    state: DownloadState(rawValue: statement.requiredText(2)) ?? .queued,
                    totalPages: statement.int(3),
                    pagesDone: statement.int(4),
                    bytes: statement.int64(5),
                    error: statement.text(6),
                    updatedAt: statement.date(7) ?? Date()
                ))
            }
            return records
        }) ?? []
    }

    private func persist(_ record: DownloadRecord) {
        try? db.execute("""
        INSERT INTO downloads (chapter_id, manga_id, state, total_pages, pages_done, bytes, error, updated_at)
        VALUES (?,?,?,?,?,?,?,?)
        ON CONFLICT(chapter_id) DO UPDATE SET
            state = excluded.state,
            total_pages = excluded.total_pages,
            pages_done = excluded.pages_done,
            bytes = excluded.bytes,
            error = excluded.error,
            updated_at = excluded.updated_at;
        """) {
            $0.bind(1, record.chapterID)
            $0.bind(2, record.mangaID)
            $0.bind(3, record.state.rawValue)
            $0.bind(4, record.totalPages)
            $0.bind(5, record.pagesDone)
            $0.bind(6, record.bytes)
            $0.bind(7, record.error)
            $0.bind(8, record.updatedAt)
        }
    }

    private func update(_ job: Job, state: DownloadState? = nil, error: String? = nil,
                        forcePersist: Bool = true) {
        let existing = records.first { $0.chapterID == job.chapter.id }
        let record = DownloadRecord(
            chapterID: job.chapter.id,
            mangaID: job.manga.id,
            state: state ?? existing?.state ?? .queued,
            totalPages: job.pages.count,
            pagesDone: job.nextIndex,
            bytes: job.bytes,
            error: error,
            updatedAt: Date()
        )
        if let index = records.firstIndex(where: { $0.chapterID == record.chapterID }) {
            records[index] = record
        } else {
            records.insert(record, at: 0)
        }
        if forcePersist || record.pagesDone % 5 == 0 {
            persist(record)
        }
    }

    // MARK: - Public API

    func record(chapterID: String) -> DownloadRecord? {
        records.first { $0.chapterID == chapterID }
    }

    func isDownloaded(mangaID: String, chapterID: String) -> Bool {
        store.hasDownload(mangaID: mangaID, chapterID: chapterID)
    }

    func enqueue(manga: Manga, chapter: Chapter) {
        if store.hasDownload(mangaID: manga.id, chapterID: chapter.id) { return }
        if let job = jobs[chapter.id] {
            if job.paused { resume(chapterID: chapter.id) }
            return
        }
        let job = Job(manga: manga, chapter: chapter)
        jobs[chapter.id] = job
        queue.append(chapter.id)
        update(job, state: .queued)
        pump()
    }

    func pause(chapterID: String) {
        guard let job = jobs[chapterID] else {
            if let record = record(chapterID: chapterID), record.state != .completed {
                persist(DownloadRecord(chapterID: record.chapterID, mangaID: record.mangaID, state: .paused,
                                       totalPages: record.totalPages, pagesDone: record.pagesDone,
                                       bytes: record.bytes, error: nil, updatedAt: Date()))
                refresh()
            }
            return
        }
        job.paused = true
        job.started = false
        job.task?.cancel()
        job.task = nil
        update(job, state: .paused)
        pump()
    }

    func resume(chapterID: String) {
        guard let job = jobs[chapterID] else {
            // Resuming after relaunch: rebuild from the database.
            guard let record = record(chapterID: chapterID),
                  let chapter = MangaRepository.shared.chapter(id: chapterID),
                  let manga = MangaRepository.shared.manga(id: chapter.mangaID) else { return }
            let newJob = Job(manga: manga, chapter: chapter)
            jobs[chapterID] = newJob
            queue.append(chapterID)
            update(newJob, state: .queued)
            pump()
            return
        }
        guard job.paused else { return }
        job.paused = false
        if job.pages.isEmpty {
            queue.append(chapterID)
        } else {
            // Keep the concurrency cap honest: this job is active again even
            // though it does not go through `pump()`.
            job.started = true
            update(job, state: .downloading)
            downloadNext(job)
        }
        pump()
    }

    func cancel(chapterID: String) {
        if let job = jobs[chapterID] {
            job.cancelled = true
            job.task?.cancel()
            jobs.removeValue(forKey: chapterID)
            queue.removeAll { $0 == chapterID }
        }
        if let record = record(chapterID: chapterID) {
            store.delete(mangaID: record.mangaID, chapterID: chapterID)
            try? db.execute("DELETE FROM downloads WHERE chapter_id = ?;") { $0.bind(1, chapterID) }
            records.removeAll { $0.chapterID == chapterID }
        }
        pump()
    }

    func delete(chapterID: String) {
        cancel(chapterID: chapterID)
    }

    /// Clears every download record and its files.
    func deleteAll() {
        let chapterIDs = records.map { $0.chapterID }
        for chapterID in chapterIDs {
            cancel(chapterID: chapterID)
        }
        DownloadStore.shared.deleteAll()
        try? db.execute("DELETE FROM downloads;")
        records = []
    }

    /// Removes downloads of chapters that are already fully read.
    func cleanupCompleted() {
        let completed = MangaRepository.shared.allChapterProgress()
            .filter { $0.completed }
            .map { $0.chapterID }
        let completedSet = Set(completed)
        for record in records where record.state == .completed && completedSet.contains(record.chapterID) {
            delete(chapterID: record.chapterID)
        }
    }

    func pauseAll() {
        for id in jobs.keys { pause(chapterID: id) }
    }

    func resumeAll() {
        for record in records where record.state == .paused || record.state == .failed {
            resume(chapterID: record.chapterID)
        }
    }

    var totalDownloadedBytes: Int64 { store.totalSize() }

    // MARK: - Engine

    private var maxConcurrent: Int {
        let configured = max(1, SettingsManager.shared.settings.maxConcurrentDownloads)
        return Platform.isLowMemoryDevice ? 1 : min(configured, 2)
    }

    private func activeCount() -> Int {
        jobs.values.filter { $0.started && !$0.paused && !$0.cancelled }.count
    }

    private func pump() {
        while activeCount() < maxConcurrent, !queue.isEmpty {
            let chapterID = queue.removeFirst()
            guard let job = jobs[chapterID], !job.paused, !job.cancelled, !job.started else { continue }
            start(job)
        }
    }

    private func start(_ job: Job) {
        job.started = true
        job.loadGeneration += 1
        let generation = job.loadGeneration
        update(job, state: .downloading)
        guard let source = SourceManager.shared.source(for: job.manga.sourceKey) else {
            fail(job, message: "The manga source is not available anymore.")
            return
        }
        source.pages(mangaKey: job.manga.key, chapterKey: job.chapter.key) { result in
            guard !job.paused, !job.cancelled, job.loadGeneration == generation else { return }
            switch result {
            case .failure(let error):
                self.fail(job, message: error.localizedDescription)
            case .success(let pages):
                job.pages = pages
                job.nextIndex = self.store.existingPageCount(mangaID: job.manga.id, chapterID: job.chapter.id)
                self.update(job, state: .downloading)
                self.downloadNext(job)
            }
        }
    }

    private func downloadNext(_ job: Job) {
        guard !job.paused, !job.cancelled else { return }
        guard job.nextIndex < job.pages.count else {
            finish(job)
            return
        }

        let free = FileStore.availableDiskSpace()
        let reserve = SettingsManager.shared.settings.reserveBytes
        guard free - job.bytes > reserve + 10_000_000 else {
            fail(job, message: "Not enough storage. Free up space or lower the storage reserve in Settings.")
            return
        }

        let page = job.pages[job.nextIndex]
        let destination = store.pageFile(mangaID: job.manga.id, chapterID: job.chapter.id, index: job.nextIndex)

        switch page.resource {
        case .text(let text):
            write(text.data(using: .utf8) ?? Data(), to: destination, job: job, isImage: false)
        case .file(let url):
            fileQueue.async {
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
                DispatchQueue.main.async {
                    if let data = data { self.write(data, to: destination, job: job, isImage: true) }
                    else { self.retryOrFail(job, message: "Could not read a local page.") }
                }
            }
        case .archive(let archiveURL, let entryName):
            fileQueue.async {
                if job.archiveURL != archiveURL {
                    job.archive = try? ZipArchive(url: archiveURL)
                    job.archiveURL = archiveURL
                }
                let data: Data?
                if let archive = job.archive, let entry = archive.entry(named: entryName) {
                    data = try? archive.data(for: entry)
                } else {
                    data = nil
                }
                DispatchQueue.main.async {
                    if let data = data { self.write(data, to: destination, job: job, isImage: true) }
                    else { self.retryOrFail(job, message: "Could not extract a page from the archive.") }
                }
            }
        case .remote(let url, let headers):
            job.task = HTTPClient.shared.get(url, headers: headers) { result in
                DispatchQueue.main.async {
                    guard !job.paused, !job.cancelled else { return }
                    switch result {
                    case .failure(let error):
                        self.retryOrFail(job, message: error.localizedDescription)
                    case .success(let response):
                        self.write(response.data, to: destination, job: job, isImage: true)
                    }
                }
            }
        }
    }

    /// Applies the user's download quality before writing (Watch Optimized
    /// downsamples to the display size to save scarce storage).
    ///
    /// Runs on `fileQueue`: decoding and re-encoding a page is exactly the kind
    /// of work that must never block the watch's main thread.
    private func prepared(_ data: Data, isImage: Bool, quality: DownloadQuality) -> Data {
        guard isImage, quality == .downsampled else {
            return data
        }
        let maxPixel = max(Platform.screenPixelSize.width, Platform.screenPixelSize.height)
        guard let image = ImageDownsampler.downsample(data: data, maxPixelSize: maxPixel),
              let jpeg = image.jpegData(compressionQuality: 0.8) else {
            return data
        }
        return jpeg
    }

    private func write(_ data: Data, to destination: URL, job: Job, isImage: Bool) {
        // Capture the setting on the caller's (main) queue; the heavy work
        // below happens on fileQueue.
        let quality = SettingsManager.shared.settings.downloadQuality
        fileQueue.async {
            do {
                let finalData = self.prepared(data, isImage: isImage, quality: quality)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try finalData.write(to: destination, options: .atomic)
                DispatchQueue.main.async {
                    guard !job.paused, !job.cancelled else { return }
                    job.retries = 0
                    job.nextIndex += 1
                    job.bytes += Int64(finalData.count)
                    self.update(job, state: .downloading)
                    self.downloadNext(job)
                }
            } catch {
                DispatchQueue.main.async {
                    self.retryOrFail(job, message: "Could not save a page: \(error.localizedDescription)")
                }
            }
        }
    }

    private func retryOrFail(_ job: Job, message: String) {
        if job.retries < 2 {
            job.retries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard !job.paused, !job.cancelled else { return }
                self.downloadNext(job)
            }
        } else {
            fail(job, message: message)
        }
    }

    private func finish(_ job: Job) {
        let pageFiles = (0..<job.pages.count).map { String(format: "page-%03d.bin", $0) }
        let textPages = job.pages.enumerated().compactMap { index, page -> Int? in
            if case .text = page.resource { return index }
            return nil
        }
        let manifest = DownloadManifest(
            mangaID: job.manga.id,
            chapterID: job.chapter.id,
            mangaTitle: job.manga.title,
            chapterTitle: job.chapter.displayTitle,
            sourceKey: job.manga.sourceKey,
            pageFiles: pageFiles,
            savedAt: Date(),
            totalBytes: job.bytes,
            textPages: textPages
        )
        do {
            try store.saveManifest(manifest)
        } catch {
            fail(job, message: "Could not save the download manifest: \(error.localizedDescription)")
            return
        }
        update(job, state: .completed, forcePersist: true)
        jobs.removeValue(forKey: job.chapter.id)
        NotificationManager.shared.notifyDownloadFinished(mangaTitle: job.manga.title,
                                                          chapterTitle: job.chapter.displayTitle)
        Haptics.play(.success)
        pump()
    }

    private func fail(_ job: Job, message: String) {
        job.started = false
        job.task = nil
        update(job, state: .failed, error: message)
        jobs.removeValue(forKey: job.chapter.id)
        Haptics.play(.failure)
        pump()
    }
}
