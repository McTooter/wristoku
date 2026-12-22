import Foundation
import Combine

struct ReaderPage: Identifiable, Equatable {
    let index: Int
    let resource: PageResource
    let title: String?

    var id: Int { index }
}

/// Drives one reading session: loads pages (downloaded first, then source),
/// restores progress, saves it back and manages chapter transitions.
final class MangaReaderModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
        case endOfChapter
    }

    let manga: Manga
    @Published private(set) var chapter: Chapter
    @Published private(set) var pages: [ReaderPage] = []
    @Published private(set) var state: LoadState = .loading
    @Published var currentPage = 0
    @Published var showControls = false
    @Published var isZoomed = false
    @Published var autoAdvance = false

    private let repository = MangaRepository.shared
    private let history = ReadingHistoryManager.shared
    private let chapterManager = ChapterManager.shared
    private let downloadManager = DownloadManager.shared
    private let sourceManager = SourceManager.shared

    private var loadToken = UUID()
    private var sessionStart = Date()
    private var pagesSeen: Set<Int> = []
    private var lastSaved = Date.distantPast
    private var didEndSession = false
    private var autoTimer: Timer?

    init(manga: Manga, chapter: Chapter) {
        self.manga = manga
        self.chapter = chapter
    }

    deinit {
        autoTimer?.invalidate()
    }

    // MARK: - Lifecycle

    func start() {
        repository.touchOpened(mangaID: manga.id)
        beginSession()
        loadPages()
    }

    func close() {
        saveProgress(force: true)
        endSession()
        stopAutoAdvance()
        if SettingsManager.shared.settings.deleteDownloadAfterReading,
           let progress = repository.chapterProgress(chapterID: chapter.id), progress.completed,
           DownloadStore.shared.hasDownload(mangaID: manga.id, chapterID: chapter.id) {
            DownloadManager.shared.delete(chapterID: chapter.id)
        }
    }

    private func beginSession() {
        sessionStart = Date()
        pagesSeen = [currentPage]
        didEndSession = false
    }

    private func endSession() {
        guard !didEndSession else { return }
        didEndSession = true
        let duration = Date().timeIntervalSince(sessionStart)
        guard duration > 10, !pagesSeen.isEmpty else { return }
        let session = ReadingSession(id: UUID().uuidString, mangaID: manga.id,
                                     chapterID: chapter.id, pagesRead: pagesSeen.count,
                                     startDate: sessionStart, endDate: Date())
        history.saveSession(session)
    }

    // MARK: - Loading

    func loadPages() {
        let token = UUID()
        loadToken = token
        state = .loading
        pages = []
        currentPage = 0

        if let manifest = DownloadStore.shared.manifest(mangaID: manga.id, chapterID: chapter.id) {
            let directory = DownloadStore.shared.directory(mangaID: manga.id, chapterID: chapter.id)
            let textPages = Set(manifest.textPages ?? [])
            var loaded: [ReaderPage] = []
            for (index, file) in manifest.pageFiles.enumerated() {
                let url = directory.appendingPathComponent(file)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                if textPages.contains(index) {
                    let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                    loaded.append(ReaderPage(index: index, resource: .text(text), title: nil))
                } else {
                    loaded.append(ReaderPage(index: index, resource: .file(url), title: nil))
                }
            }
            if !loaded.isEmpty {
                apply(pages: loaded, token: token)
                return
            }
        }

        guard let source = sourceManager.source(for: manga.sourceKey) else {
            state = .failed("The source for this manga is no longer configured.\nAdd it in Settings → Sources.")
            return
        }
        source.pages(mangaKey: manga.key, chapterKey: chapter.key) { [weak self] result in
            guard let self = self, self.loadToken == token else { return }
            switch result {
            case .failure(let error):
                self.state = .failed(error.localizedDescription)
            case .success(let chapterPages):
                let mapped = chapterPages.map {
                    ReaderPage(index: $0.index, resource: $0.resource, title: $0.title)
                }
                self.apply(pages: mapped, token: token)
            }
        }
    }

    private func apply(pages: [ReaderPage], token: UUID) {
        guard loadToken == token else { return }
        self.pages = pages
        self.currentPage = restoredPage(totalPages: pages.count)
        self.state = .ready
        pagesSeen.insert(currentPage)
        prefetch(around: currentPage)
    }

    private func restoredPage(totalPages: Int) -> Int {
        guard totalPages > 0 else { return 0 }
        if let progress = repository.chapterProgress(chapterID: chapter.id) {
            if progress.completed { return 0 }
            return min(max(0, progress.page), totalPages - 1)
        }
        if let progress = repository.mangaProgress(mangaID: manga.id),
           progress.lastChapterID == chapter.id {
            return min(max(0, progress.lastPage), totalPages - 1)
        }
        return 0
    }

    func retry() {
        loadPages()
    }

    // MARK: - Paging

    var isRTL: Bool {
        SettingsManager.shared.settings.readingDirection == .rightToLeft
    }

    func setPage(_ index: Int, userInitiated: Bool = true) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(0, index), pages.count - 1)
        guard clamped != currentPage else { return }
        currentPage = clamped
        pagesSeen.insert(clamped)
        if userInitiated {
            Haptics.play(.pageTurn)
            if clamped == pages.count - 1 {
                markChapterCompleteIfNeeded()
            }
        }
        saveProgress()
        prefetch(around: clamped)
    }

    func pageBecameVisible(_ index: Int) {
        guard index != currentPage else { return }
        currentPage = min(max(0, index), max(0, pages.count - 1))
        pagesSeen.insert(currentPage)
        saveProgress()
    }

    func goToNextPage() {
        if currentPage + 1 >= pages.count {
            state = .endOfChapter
            stopAutoAdvance()
        } else {
            setPage(currentPage + 1)
        }
    }

    func goToPreviousPage() {
        if currentPage > 0 { setPage(currentPage - 1) }
    }

    func handleTap(at x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let third = width / 3
        let inverted = SettingsManager.shared.settings.tapZonesInverted
        var action: TapAction
        if x < third {
            action = isRTL ? .next : .previous
        } else if x > third * 2 {
            action = isRTL ? .previous : .next
        } else {
            action = .controls
        }
        if inverted {
            switch action {
            case .next: action = .previous
            case .previous: action = .next
            case .controls: break
            }
        }
        switch action {
        case .next: goToNextPage()
        case .previous: goToPreviousPage()
        case .controls:
            showControls.toggle()
            Haptics.play(.tap)
        }
    }

    private enum TapAction {
        case next, previous, controls
    }

    // MARK: - Chapters

    var hasNextChapter: Bool {
        chapterManager.nextChapter(mangaID: manga.id, after: chapter.id) != nil
    }

    var hasPreviousChapter: Bool {
        chapterManager.previousChapter(mangaID: manga.id, before: chapter.id) != nil
    }

    func openNextChapter() {
        guard let next = chapterManager.nextChapter(mangaID: manga.id, after: chapter.id) else {
            state = .endOfChapter
            return
        }
        open(chapter: next)
    }

    func openPreviousChapter() {
        guard let previous = chapterManager.previousChapter(mangaID: manga.id, before: chapter.id) else { return }
        open(chapter: previous)
    }

    func open(chapter newChapter: Chapter) {
        saveProgress(force: true)
        endSession()
        chapter = newChapter
        currentPage = 0
        state = .loading
        showControls = false
        stopAutoAdvance()
        beginSession()
        loadPages()
    }

    func dismissEndTransition() {
        if state == .endOfChapter { state = .ready }
    }

    // MARK: - Progress

    private func markChapterCompleteIfNeeded() {
        guard !pages.isEmpty else { return }
        repository.saveProgress(mangaID: manga.id, chapterID: chapter.id,
                                page: pages.count - 1, totalPages: pages.count,
                                completed: true)
    }

    func saveProgress(force: Bool = false) {
        guard !pages.isEmpty else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastSaved) > 2 else { return }
        lastSaved = now

        let page = min(max(0, currentPage), pages.count - 1)
        let total = pages.count
        let completed = page >= total - 1
        repository.saveProgress(mangaID: manga.id, chapterID: chapter.id, page: page,
                                totalPages: total, completed: completed)
        history.record(mangaID: manga.id, chapterID: chapter.id, page: page, totalPages: total)

        let settings = SettingsManager.shared.settings
        if settings.syncEnabled {
            SyncManager.shared.queueProgress(mangaID: manga.id, chapterID: chapter.id,
                                             page: page, totalPages: total, completed: completed,
                                             updatedAt: now)
        }
        if settings.trackerSyncEnabled && completed {
            TrackerManager.shared.chapterCompleted(mangaID: manga.id, chapter: chapter)
        }
    }

    // MARK: - Prefetch

    private func prefetch(around index: Int) {
        let offsets = Platform.isLowMemoryDevice ? [1] : [1, 2, -1]
        for offset in offsets {
            let target = index + offset
            guard target >= 0, target < pages.count else { continue }
            let resource = pages[target].resource
            if case .text = resource { continue }
            _ = ImageCacheManager.shared.load(resource, targetSize: Platform.screenSize) { _ in }
        }
    }

    // MARK: - Auto advance

    func toggleAutoAdvance() {
        if autoAdvance {
            stopAutoAdvance()
        } else {
            autoAdvance = true
            scheduleAutoAdvance()
            Haptics.play(.success)
        }
    }

    private func scheduleAutoAdvance() {
        autoTimer?.invalidate()
        let speed = SettingsManager.shared.settings.autoScrollSpeed
        let interval = max(1.5, 15.0 - speed / 10.0)
        autoTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.autoAdvance else { return }
                if self.currentPage + 1 < self.pages.count {
                    self.setPage(self.currentPage + 1, userInitiated: false)
                } else {
                    self.stopAutoAdvance()
                    self.state = .endOfChapter
                }
            }
        }
    }

    func stopAutoAdvance() {
        autoAdvance = false
        autoTimer?.invalidate()
        autoTimer = nil
    }
}
