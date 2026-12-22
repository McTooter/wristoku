import Foundation
import Combine

/// State for the manga detail screen.
final class MangaDetailModel: ObservableObject {
    @Published var manga: Manga
    @Published var chapters: [Chapter] = []
    @Published var completedIDs: Set<String> = []
    @Published var isInLibrary = false
    @Published var isLoading = false
    @Published var error: String?

    private let repository = MangaRepository.shared
    private let chapterManager = ChapterManager.shared
    private let source: MangaSource?

    init(manga: Manga) {
        self.manga = manga
        self.source = SourceManager.shared.source(for: manga.sourceKey)
    }

    func start() {
        repository.save(manga)
        isInLibrary = repository.isInLibrary(mangaID: manga.id)
        chapters = ordered(repository.chapters(mangaID: manga.id, ascending: false))
        completedIDs = repository.completedChapterIDs(mangaID: manga.id)
        refreshDetails()
        if chapters.isEmpty { loadChapters() }
    }

    /// Honors the "Chapters newest first" setting.
    private func ordered(_ list: [Chapter]) -> [Chapter] {
        SettingsManager.shared.settings.chapterSortAscending ? Array(list.reversed()) : list
    }

    func refreshDetails() {
        guard let source = source else { return }
        source.mangaDetails(key: manga.key) { [weak self] result in
            guard let self = self else { return }
            if case .success(let detailed) = result {
                self.manga = detailed
                self.repository.save(detailed)
            }
        }
    }

    func loadChapters() {
        guard let source = source else {
            if chapters.isEmpty {
                error = "This source is not configured. Stored chapters are still readable."
            }
            return
        }
        isLoading = true
        error = nil
        chapterManager.fetch(manga: manga, source: source) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let chapters):
                self.chapters = self.ordered(chapters)
                self.completedIDs = self.repository.completedChapterIDs(mangaID: self.manga.id)
            case .failure(let failure):
                self.error = failure.localizedDescription
            }
        }
    }

    var nextChapter: Chapter? {
        guard !chapters.isEmpty else { return nil }
        if let unread = chapterManager.firstUnread(mangaID: manga.id) { return unread }
        return chapters.last
    }

    func toggleLibrary() {
        if isInLibrary {
            repository.removeFromLibrary(mangaID: manga.id)
        } else {
            repository.addToLibrary(mangaID: manga.id)
        }
        isInLibrary.toggle()
        Haptics.play(.success)
    }

    func markRead(_ chapter: Chapter) {
        let total = repository.chapterProgress(chapterID: chapter.id)?.totalPages ?? 0
        repository.saveProgress(mangaID: manga.id, chapterID: chapter.id,
                                page: max(0, total - 1), totalPages: total, completed: true)
        completedIDs.insert(chapter.id)
    }

    func markUnread(_ chapter: Chapter) {
        repository.markChapterUnread(chapterID: chapter.id)
        completedIDs.remove(chapter.id)
    }

    func download(_ chapter: Chapter) {
        DownloadManager.shared.enqueue(manga: manga, chapter: chapter)
    }

    func isDownloaded(_ chapter: Chapter) -> Bool {
        DownloadStore.shared.hasDownload(mangaID: manga.id, chapterID: chapter.id)
    }
}
