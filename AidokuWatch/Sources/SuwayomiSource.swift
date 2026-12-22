import Foundation

/// Suwayomi / Tachidesk server source (REST v1).
///
/// Browses the server library and reads chapters. Browsing individual server
/// sources is intentionally not exposed: the watch UI has no room for the
/// nested source browser, and the server library is the useful subset.
final class SuwayomiSource: MangaSource {
    let key: String
    let name: String
    let iconSystemName = "arrow.triangle.2.circlepath"
    let language = "en"

    var supportsSearch: Bool { true }
    var supportsPopular: Bool { true }
    var supportsLatest: Bool { true }

    private let baseURL: URL
    private let headers: [String: String]
    private let workQueue = DispatchQueue(label: "app.aidoku.suwayomi", qos: .userInitiated)

    init(record: SourceRecord, password: String?) {
        key = record.key
        name = record.name
        baseURL = URL(string: record.baseURL ?? "") ?? URL(string: "http://localhost:4567")!
        if let username = record.username, !username.isEmpty, let password = password {
            headers = ["Authorization": HTTPClient.basicAuth(username: username, password: password)]
        } else {
            headers = [:]
        }
    }

    // MARK: - Networking

    private func request(path: String, query: [URLQueryItem] = [],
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
        request(path: path, query: query) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let response):
                guard let object = response.json() else {
                    completion(.failure(SourceError.parsing("Suwayomi returned non-JSON data.")))
                    return
                }
                completion(.success(object))
            }
        }
    }

    // MARK: - Library

    private func library(completion: @escaping (Result<[Manga], Error>) -> Void) {
        json("/api/v1/manga") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let array = object as? [[String: Any]] ?? []
                let manga = array.compactMap { self.manga(from: $0) }
                SourceCallback.finish(completion, .success(manga))
            }
        }
    }

    private func manga(from json: [String: Any]) -> Manga? {
        guard let id = json["id"] as? Int else { return nil }
        let title = (json["title"] as? String) ?? "Untitled"
        let author = json["author"] as? String
        let artist = json["artist"] as? String
        let summary = json["description"] as? String
        let genres = (json["genre"] as? [String]) ?? []
        let status = MangaStatus(tolerant: json["status"] as? String)
        return Manga(sourceKey: key, key: String(id), title: title, author: author,
                     artist: artist, summary: summary, genres: genres, status: status)
    }

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        library { result in
            switch result {
            case .failure(let error): SourceCallback.finish(completion, .failure(error))
            case .success(let manga): SourceCallback.finish(completion, .success(Self.paginate(manga, page: page)))
            }
        }
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        popularManga(page: page, completion: completion)
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        library { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let manga):
                let needle = query.lowercased()
                let matches = manga.filter { $0.title.lowercased().contains(needle) }
                SourceCallback.finish(completion, .success(Self.paginate(matches, page: page)))
            }
        }
    }

    private static func paginate(_ items: [Manga], page: Int) -> [Manga] {
        let pageSize = 30
        let start = max(0, (page - 1) * pageSize)
        guard start < items.count else { return [] }
        return Array(items[start..<min(items.count, start + pageSize)])
    }

    // MARK: - Details

    func mangaDetails(key mangaKey: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        json("/api/v1/manga/\(mangaKey)") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                guard let json = object as? [String: Any], var manga = self.manga(from: json) else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Unexpected Suwayomi manga data.")))
                    return
                }
                self.downloadCover(json: json, mangaID: mangaKey) { coverPath in
                    manga.coverPath = coverPath
                    SourceCallback.finish(completion, .success(manga))
                }
            }
        }
    }

    private func downloadCover(json: [String: Any], mangaID: String, completion: @escaping (String?) -> Void) {
        guard let raw = json["thumbnailUrl"] as? String,
              let url = URL(string: raw, relativeTo: baseURL)?.absoluteURL else {
            completion(nil)
            return
        }
        HTTPClient.shared.get(url, headers: headers) { result in
            guard case .success(let response) = result,
                  let jpeg = ImageDownsampler.coverJPEG(from: response.data) else {
                completion(nil)
                return
            }
            let fileName = StableHash.hex(self.key + "|" + mangaID) + ".jpg"
            do {
                try jpeg.write(to: FileStore.coversDirectory.appendingPathComponent(fileName), options: .atomic)
                completion(fileName)
            } catch {
                completion(nil)
            }
        }
    }

    // MARK: - Chapters

    func chapters(mangaKey: String, completion: @escaping (Result<[Chapter], Error>) -> Void) {
        let mangaID = MangaIdentity.make(sourceKey: key, mangaKey: mangaKey)
        json("/api/v1/manga/\(mangaKey)/chapters") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let array = object as? [[String: Any]] ?? []
                let chapters = array.enumerated().compactMap { position, json -> Chapter? in
                    guard let index = json["index"] as? Int else { return nil }
                    let title = (json["name"] as? String) ?? "Chapter"
                    let number = (json["chapterNumber"] as? Double).map(Float.init)
                    let uploaded = (json["uploadDate"] as? Double).map {
                        Date(timeIntervalSince1970: $0 / 1000)
                    }
                    return Chapter(mangaID: mangaID, key: String(index), title: title,
                                   number: number, dateUploaded: uploaded, sourceOrder: position)
                }
                SourceCallback.finish(completion, .success(chapters.normalizedChapterOrder()))
            }
        }
    }

    // MARK: - Pages

    func pages(mangaKey: String, chapterKey: String,
               completion: @escaping (Result<[ChapterPage], Error>) -> Void) {
        json("/api/v1/manga/\(mangaKey)/chapter/\(chapterKey)") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let json = object as? [String: Any] ?? [:]
                let pageCount = json["pageCount"] as? Int ?? 0
                guard pageCount > 0 else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Suwayomi reports no pages.")))
                    return
                }
                var pages: [ChapterPage] = []
                for index in 0..<pageCount {
                    guard var components = URLComponents(url: self.baseURL, resolvingAgainstBaseURL: false) else { continue }
                    let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
                    components.path = basePath + "/api/v1/manga/\(mangaKey)/chapter/\(chapterKey)/page/\(index)"
                    guard let url = components.url else { continue }
                    pages.append(ChapterPage(index: index,
                                             resource: .remote(url, headers: self.headers),
                                             title: nil))
                }
                SourceCallback.finish(completion, .success(pages))
            }
        }
    }
}
