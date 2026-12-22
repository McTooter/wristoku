import Foundation
import Combine

/// Observable facade over the library tables for SwiftUI screens.
final class MangaLibraryManager: ObservableObject {
    static let shared = MangaLibraryManager()

    @Published private(set) var entries: [LibraryEntry] = []
    @Published private(set) var categories: [Category] = []
    @Published private(set) var isLoading = false
    @Published var filter = LibraryFilter() {
        didSet {
            if filter != oldValue {
                refresh()
                if oldValue.sort != filter.sort {
                    SettingsManager.shared.update { $0.librarySort = filter.sort }
                }
                if oldValue.ascending != filter.ascending {
                    SettingsManager.shared.update { $0.librarySortAscending = filter.ascending }
                }
            }
        }
    }

    private let repository = MangaRepository.shared
    private var observer: NSObjectProtocol?

    private init() {
        filter.sort = SettingsManager.shared.settings.librarySort
        filter.ascending = SettingsManager.shared.settings.librarySortAscending
        observer = NotificationCenter.default.addObserver(forName: .aidokuDataChanged,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func refresh() {
        isLoading = true
        let currentFilter = filter
        DispatchQueue.global(qos: .userInitiated).async {
            let entries = MangaRepository.shared.libraryEntries(filter: currentFilter)
            let categories = CategoryManager.shared.all()
            DispatchQueue.main.async {
                self.entries = entries
                self.categories = categories
                self.isLoading = false
            }
        }
    }

    func toggleFavorite(_ entry: LibraryEntry) {
        repository.setFavorite(mangaID: entry.manga.id, favorite: !entry.favorite)
        Haptics.play(.tap)
        refresh()
    }

    func remove(_ entry: LibraryEntry) {
        repository.removeFromLibrary(mangaID: entry.manga.id)
        refresh()
    }

    func add(_ manga: Manga) {
        repository.save(manga)
        repository.addToLibrary(mangaID: manga.id)
        Haptics.play(.success)
        refresh()
    }
}
