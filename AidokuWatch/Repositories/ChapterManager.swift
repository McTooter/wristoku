import Foundation

/// Coordinates chapters between sources and the local database.
final class ChapterManager {
    static let shared = ChapterManager()
    private let repository = MangaRepository.shared

    private init() {}

    func chapters(mangaID: String, ascending: Bool = false) -> [Chapter] {
        repository.chapters(mangaID: mangaID, ascending: ascending)
    }

    func chapter(id: String) -> Chapter? {
        repository.chapter(id: id)
    }

    /// Fetches chapters from the source, stores them and records updates.
    func fetch(manga: Manga, source: MangaSource,
               completion: @escaping (Result<[Chapter], Error>) -> Void) {
        let before = Set(repository.chapters(mangaID: manga.id).map { $0.id })
        source.chapters(mangaKey: manga.key) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let chapters):
                self.repository.replaceChapters(mangaID: manga.id, with: chapters)
                let isInLibrary = self.repository.isInLibrary(mangaID: manga.id)
                if isInLibrary && !before.isEmpty {
                    var newCount = 0
                    for chapter in chapters where !before.contains(chapter.id) {
                        UpdateManager.shared.record(mangaID: manga.id, chapterID: chapter.id,
                                                    date: chapter.dateUploaded ?? Date())
                        newCount += 1
                    }
                    if newCount > 0 {
                        NotificationManager.shared.notifyNewChapters(mangaTitle: manga.title,
                                                                    count: newCount,
                                                                    mangaID: manga.id)
                    }
                }
                let stored = self.repository.chapters(mangaID: manga.id, ascending: false)
                if !chapters.isEmpty {
                    self.repository.touchManga(id: manga.id)
                }
                completion(.success(stored))
            }
        }
    }

    func nextChapter(mangaID: String, after chapterID: String) -> Chapter? {
        let ascending = repository.chapters(mangaID: mangaID, ascending: true)
        guard let index = ascending.firstIndex(where: { $0.id == chapterID }),
              index + 1 < ascending.count else { return nil }
        return ascending[index + 1]
    }

    func previousChapter(mangaID: String, before chapterID: String) -> Chapter? {
        let ascending = repository.chapters(mangaID: mangaID, ascending: true)
        guard let index = ascending.firstIndex(where: { $0.id == chapterID }),
              index > 0 else { return nil }
        return ascending[index - 1]
    }

    func markRead(chapter: Chapter) {
        let total = repository.chapterProgress(chapterID: chapter.id)?.totalPages ?? 0
        repository.markChapterRead(chapterID: chapter.id, mangaID: chapter.mangaID, totalPages: total)
    }

    func markUnread(chapter: Chapter) {
        repository.markChapterUnread(chapterID: chapter.id)
    }

    func unreadCount(mangaID: String) -> Int {
        let all = repository.chapters(mangaID: mangaID)
        let completed = repository.completedChapterIDs(mangaID: mangaID)
        return max(0, all.count - completed.count)
    }

    func firstUnread(mangaID: String) -> Chapter? {
        let completed = repository.completedChapterIDs(mangaID: mangaID)
        let ascending = repository.chapters(mangaID: mangaID, ascending: true)
        return ascending.first { !completed.contains($0.id) } ?? ascending.last
    }
}
