import Foundation

/// Komga server source (REST API v1).
///
/// Auth: HTTP Basic with email/password. If only a password is configured it is
/// sent as an `X-API-Key` (Komga API key).
final class KomgaSource: MangaSource {
    let key: String
    let name: String
    let iconSystemName = "server.rack"
    let language = "en"

    var supportsSearch: Bool { true }
    var supportsPopular: Bool { true }
    var supportsLatest: Bool { true }

    private let baseURL: URL
    private let headers: [String: String]
    private let workQueue = DispatchQueue(label: "app.aidoku.komga", qos: .userInitiated)

    init(record: SourceRecord, password: String?) {
        key = record.key
        name = record.name
        baseURL = URL(string: record.baseURL ?? "") ?? URL(string: "http://localhost:25600")!
        if let username = record.username, !username.isEmpty, let password = password {
            headers = ["Authorization": HTTPClient.basicAuth(username: username, password: password)]
        } else if let password = password, !password.isEmpty {
            headers = ["X-API-Key": password]
        } else {
            headers = [:]
        }
    }

    // MARK: - Networking

    private func request(_ path: String, query: [URLQueryItem] = [],
                         completion: @escaping (Result<HTTPClient.Response, Error>) -> Void) {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            completion(.failure(SourceError.notConfigured("Invalid server URL.")))
            return
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            completion(.failure(SourceError.notConfigured("Invalid server URL.")))
            return
        }
        HTTPClient.shared.get(url, headers: headers, completion: completion)
    }

    private func json(_ path: String, query: [URLQueryItem] = [],
                      completion: @escaping (Result<Any, Error>) -> Void) {
        request(path, query: query) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let response):
                guard let object = response.json() else {
                    completion(.failure(SourceError.parsing("Komga returned non-JSON data.")))
                    return
                }
                completion(.success(object))
            }
        }
    }

    // MARK: - Browsing

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        series(page: page, sort: "metadata.title,asc", search: nil, completion: completion)
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        series(page: page, sort: "lastModified,desc", search: nil, completion: completion)
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        series(page: page, sort: "metadata.title,asc", search: query, completion: completion)
    }

    private func series(page: Int, sort: String, search: String?,
                        completion: @escaping (Result<[Manga], Error>) -> Void) {
        var query = [URLQueryItem(name: "page", value: String(max(0, page - 1))),
                     URLQueryItem(name: "size", value: "30"),
                     URLQueryItem(name: "sort", value: sort)]
        if let search = search, !search.isEmpty {
            query.append(URLQueryItem(name: "search", value: search))
        }
        json("/api/v1/series", query: query) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let dictionary = object as? [String: Any] ?? [:]
                let content = dictionary["content"] as? [[String: Any]] ?? []
                let manga = content.compactMap { self.manga(fromSeries: $0) }
                SourceCallback.finish(completion, .success(manga))
            }
        }
    }

    private func manga(fromSeries json: [String: Any]) -> Manga? {
        guard let id = json["id"] as? String else { return nil }
        let metadata = json["metadata"] as? [String: Any] ?? [:]
        let title = (metadata["title"] as? String) ?? (json["title"] as? String) ?? "Untitled"
        let summary = metadata["summary"] as? String
        let author = metadata["author"] as? String
        var genres = (metadata["tags"] as? [String]) ?? []
        genres += (metadata["genre"] as? [String]) ?? []
        let status = MangaStatus(tolerant: metadata["status"] as? String)
        return Manga(sourceKey: key, key: id, title: title, author: author,
                     summary: summary, genres: genres, status: status)
    }

    // MARK: - Details

    func mangaDetails(key mangaKey: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        json("/api/v1/series/\(mangaKey)") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                guard let json = object as? [String: Any],
                      var manga = self.manga(fromSeries: json) else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Unexpected Komga series data.")))
                    return
                }
                self.downloadCover(seriesID: mangaKey) { coverPath in
                    manga.coverPath = coverPath
                    SourceCallback.finish(completion, .success(manga))
                }
            }
        }
    }

    private func downloadCover(seriesID: String, completion: @escaping (String?) -> Void) {
        request("/api/v1/series/\(seriesID)/thumbnail") { result in
            guard case .success(let response) = result,
                  let jpeg = ImageDownsampler.coverJPEG(from: response.data) else {
                completion(nil)
                return
            }
            let fileName = StableHash.hex(self.key + "|" + seriesID) + ".jpg"
            let url = FileStore.coversDirectory.appendingPathComponent(fileName)
            do {
                try jpeg.write(to: url, options: .atomic)
                completion(fileName)
            } catch {
                completion(nil)
            }
        }
    }

    // MARK: - Chapters

    func chapters(mangaKey: String, completion: @escaping (Result<[Chapter], Error>) -> Void) {
        let mangaID = MangaIdentity.make(sourceKey: key, mangaKey: mangaKey)
        fetchBooks(seriesID: mangaKey, page: 0, collected: []) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let books):
                let chapters = books.enumerated().map { index, book -> Chapter in
                    let metadata = book["metadata"] as? [String: Any] ?? [:]
                    let name = (book["name"] as? String) ?? (metadata["title"] as? String) ?? "Chapter"
                    var number = metadata["numberSort"] as? Double
                    if number == nil, let raw = metadata["number"] as? String { number = Double(raw) }
                    let date = Self.date(from: metadata["releaseDate"] as? String)
                    return Chapter(mangaID: mangaID, key: (book["id"] as? String) ?? UUID().uuidString,
                                   title: name, number: number.map(Float.init),
                                   dateUploaded: date, sourceOrder: index)
                }
                SourceCallback.finish(completion, .success(chapters.normalizedChapterOrder()))
            }
        }
    }

    private func fetchBooks(seriesID: String, page: Int, collected: [[String: Any]],
                            completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        let query = [URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "size", value: "200"),
                     URLQueryItem(name: "sort", value: "metadata.numberSort,asc")]
        json("/api/v1/series/\(seriesID)/books", query: query) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let object):
                let dictionary = object as? [String: Any] ?? [:]
                let content = dictionary["content"] as? [[String: Any]] ?? []
                let gathered = collected + content
                let totalPages = dictionary["totalPages"] as? Int ?? 1
                if page + 1 < totalPages {
                    self.fetchBooks(seriesID: seriesID, page: page + 1, collected: gathered, completion: completion)
                } else {
                    completion(.success(gathered))
                }
            }
        }
    }

    // MARK: - Pages

    func pages(mangaKey: String, chapterKey: String,
               completion: @escaping (Result<[ChapterPage], Error>) -> Void) {
        json("/api/v1/books/\(chapterKey)/pages") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let pageList = object as? [[String: Any]] ?? []
                guard !pageList.isEmpty else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Komga returned no pages.")))
                    return
                }
                var pages: [ChapterPage] = []
                for (index, page) in pageList.enumerated() {
                    let number = (page["number"] as? Int) ?? (index + 1)
                    guard var components = URLComponents(url: self.baseURL, resolvingAgainstBaseURL: false) else { continue }
                    let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
                    components.path = basePath + "/api/v1/books/\(chapterKey)/pages/\(number)"
                    guard let url = components.url else { continue }
                    pages.append(ChapterPage(index: index,
                                             resource: .remote(url, headers: self.headers),
                                             title: page["fileName"] as? String))
                }
                SourceCallback.finish(completion, .success(pages))
            }
        }
    }

    // MARK: - Dates

    private static func date(from string: String?) -> Date? {
        guard let string = string else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) { return date }
        let simple = DateFormatter()
        simple.dateFormat = "yyyy-MM-dd"
        return simple.date(from: string)
    }
}
