import Foundation

// MARK: - Errors

enum SourceError: Error, LocalizedError {
    case unsupported(String)
    case notConfigured(String)
    case network(String)
    case parsing(String)
    case notFound
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unsupported(let what): return "\(what) is not supported by this source."
        case .notConfigured(let message): return message
        case .network(let message): return "Network error: \(message)"
        case .parsing(let message): return "Could not read the source response: \(message)"
        case .notFound: return "Not found."
        case .cancelled: return "Cancelled."
        }
    }
}

// MARK: - Page resources

/// Where a page image comes from. Downloads and the reader both understand
/// these three shapes, whether the chapter is remote, local or inside a CBZ.
enum PageResource: Equatable {
    case remote(URL, headers: [String: String])
    case file(URL)
    case archive(archiveURL: URL, entryName: String)
    case text(String)
}

struct ChapterPage: Equatable {
    let index: Int
    let resource: PageResource
    let title: String?

    init(index: Int, resource: PageResource, title: String? = nil) {
        self.index = index
        self.resource = resource
        self.title = title
    }
}

// MARK: - Source protocol

/// A source of manga. Watch-safe subset of Aidoku's source concept.
///
/// Implementations call completion handlers on the main queue.
protocol MangaSource: AnyObject {
    var key: String { get }
    var name: String { get }
    var iconSystemName: String { get }
    var language: String { get }

    var supportsSearch: Bool { get }
    var supportsPopular: Bool { get }
    var supportsLatest: Bool { get }

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void)
    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void)
    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void)
    func mangaDetails(key: String, completion: @escaping (Result<Manga, Error>) -> Void)
    func chapters(mangaKey: String, completion: @escaping (Result<[Chapter], Error>) -> Void)
    func pages(mangaKey: String, chapterKey: String, completion: @escaping (Result<[ChapterPage], Error>) -> Void)
}

extension MangaSource {
    var iconSystemName: String { "book.closed" }
    var language: String { "en" }
    var supportsSearch: Bool { false }
    var supportsPopular: Bool { false }
    var supportsLatest: Bool { false }

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        completion(.failure(SourceError.unsupported("Popular manga")))
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        completion(.failure(SourceError.unsupported("Latest manga")))
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        completion(.failure(SourceError.unsupported("Search")))
    }
}

// MARK: - Helpers

enum SourceCallback {
    /// Guarantees the completion handler runs on the main queue exactly once.
    static func finish<T>(_ completion: @escaping (Result<T, Error>) -> Void, _ result: Result<T, Error>) {
        DispatchQueue.main.async { completion(result) }
    }
}
