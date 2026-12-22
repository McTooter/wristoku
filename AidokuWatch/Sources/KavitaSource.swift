import Foundation

/// Kavita server source.
///
/// Kavita's API surface changes between server versions; every endpoint here is
/// defensive and reports the server's answer instead of pretending to work.
/// Auth: API key -> `/api/Plugin/authenticate` -> JWT bearer token.
final class KavitaSource: MangaSource {
    let key: String
    let name: String
    let iconSystemName = "books.vertical"
    let language = "en"

    var supportsSearch: Bool { true }
    var supportsPopular: Bool { true }
    var supportsLatest: Bool { true }

    private let baseURL: URL
    private let apiKey: String
    private let lock = NSLock()
    private var token: String?
    private let workQueue = DispatchQueue(label: "app.aidoku.kavita", qos: .userInitiated)

    init(record: SourceRecord, password: String?) {
        key = record.key
        name = record.name
        baseURL = URL(string: record.baseURL ?? "") ?? URL(string: "http://localhost:5000")!
        apiKey = password ?? ""
    }

    // MARK: - Auth

    private func authenticate(completion: @escaping (Result<[String: String], Error>) -> Void) {
        lock.lock()
        if let token = token {
            lock.unlock()
            completion(.success(["Authorization": "Bearer \(token)"]))
            return
        }
        lock.unlock()

        guard !apiKey.isEmpty else {
            completion(.failure(SourceError.notConfigured("Kavita needs an API key (Settings → Sources).")))
            return
        }
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            completion(.failure(SourceError.notConfigured("Invalid Kavita URL.")))
            return
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + "/api/Plugin/authenticate"
        components.queryItems = [URLQueryItem(name: "apiKey", value: apiKey),
                                 URLQueryItem(name: "pluginName", value: "AidokuWatch")]
        guard let url = components.url else {
            completion(.failure(SourceError.notConfigured("Invalid Kavita URL.")))
            return
        }
        HTTPClient.shared.post(url, headers: [:], body: Data()) { result in
            switch result {
            case .failure:
                completion(.failure(SourceError.notConfigured("Kavita rejected the API key or is unreachable.")))
            case .success(let response):
                let json = response.jsonObject() ?? [:]
                guard let received = json["token"] as? String, !received.isEmpty else {
                    completion(.failure(SourceError.parsing("Kavita did not return a token.")))
                    return
                }
                self.lock.lock()
                self.token = received
                self.lock.unlock()
                completion(.success(["Authorization": "Bearer \(received)"]))
            }
        }
    }

    private func request(_ path: String, query: [URLQueryItem] = [],
                         completion: @escaping (Result<HTTPClient.Response, Error>) -> Void) {
        authenticate { authResult in
            switch authResult {
            case .failure(let error):
                completion(.failure(error))
            case .success(let headers):
                guard var components = URLComponents(url: self.baseURL, resolvingAgainstBaseURL: false) else {
                    completion(.failure(SourceError.notConfigured("Invalid Kavita URL.")))
                    return
                }
                let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
                components.path = basePath + path
                components.queryItems = query.isEmpty ? nil : query
                guard let url = components.url else {
                    completion(.failure(SourceError.notConfigured("Invalid Kavita URL.")))
                    return
                }
                HTTPClient.shared.get(url, headers: headers, completion: completion)
            }
        }
    }

    private func json(_ path: String, query: [URLQueryItem] = [],
                      completion: @escaping (Result<Any, Error>) -> Void) {
        request(path, query: query) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let response):
                guard let object = response.json() else {
                    completion(.failure(SourceError.parsing("Kavita returned non-JSON data.")))
                    return
                }
                completion(.success(object))
            }
        }
    }

    // MARK: - Browsing

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        seriesList(page: page, path: "/api/Series/all-v2", completion: completion)
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        seriesList(page: page, path: "/api/Series/recently-updated-v2") { result in
            if case .failure = result {
                // Older servers lack the v2 endpoint.
                self.seriesList(page: page, path: "/api/Series/all-v2", completion: completion)
            } else {
                completion(result)
            }
        }
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        json("/api/Search/search", query: [URLQueryItem(name: "queryString", value: query),
                                           URLQueryItem(name: "includeChapterAndFiles", value: "false")]) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                var manga: [Manga] = []
                if let array = object as? [[String: Any]] {
                    for item in array {
                        let id = item["seriesId"] as? Int ?? item["id"] as? Int
                        let title = (item["seriesName"] as? String) ?? (item["name"] as? String) ?? (item["title"] as? String)
                        if let id = id, let title = title {
                            manga.append(Manga(sourceKey: self.key, key: String(id), title: title))
                        }
                    }
                }
                SourceCallback.finish(completion, .success(manga))
            }
        }
    }

    private func seriesList(page: Int, path: String,
                            completion: @escaping (Result<[Manga], Error>) -> Void) {
        json(path, query: [URLQueryItem(name: "pageNumber", value: String(max(0, page - 1))),
                           URLQueryItem(name: "pageSize", value: "30")]) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                var series: [[String: Any]] = []
                if let array = object as? [[String: Any]] {
                    series = array
                } else if let dictionary = object as? [String: Any] {
                    series = (dictionary["result"] as? [[String: Any]])
                        ?? (dictionary["items"] as? [[String: Any]])
                        ?? (dictionary["series"] as? [[String: Any]])
                        ?? []
                }
                let manga = series.compactMap { self.manga(fromSeries: $0) }
                SourceCallback.finish(completion, .success(manga))
            }
        }
    }

    private func manga(fromSeries json: [String: Any]) -> Manga? {
        guard let id = json["id"] as? Int else { return nil }
        let title = (json["name"] as? String) ?? (json["localizedName"] as? String) ?? (json["originalName"] as? String) ?? "Untitled"
        let summary = json["summary"] as? String
        let author = (json["writers"] as? [String])?.first
        let genres = (json["genres"] as? [String]) ?? []
        return Manga(sourceKey: key, key: String(id), title: title, author: author,
                     summary: summary, genres: genres)
    }

    // MARK: - Details

    func mangaDetails(key mangaKey: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        guard let id = Int(mangaKey) else {
            SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid series id.")))
            return
        }
        json("/api/Series/\(id)") { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                guard let json = object as? [String: Any], var manga = self.manga(fromSeries: json) else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Unexpected Kavita series data.")))
                    return
                }
                self.downloadCover(seriesID: id) { coverPath in
                    manga.coverPath = coverPath
                    SourceCallback.finish(completion, .success(manga))
                }
            }
        }
    }

    private func downloadCover(seriesID: Int, completion: @escaping (String?) -> Void) {
        request("/api/Series/series-cover", query: [URLQueryItem(name: "seriesId", value: String(seriesID))]) { result in
            guard case .success(let response) = result,
                  let jpeg = ImageDownsampler.coverJPEG(from: response.data) else {
                completion(nil)
                return
            }
            let fileName = StableHash.hex(self.key + "|" + String(seriesID)) + ".jpg"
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
        guard let id = Int(mangaKey) else {
            SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid series id.")))
            return
        }
        let mangaID = MangaIdentity.make(sourceKey: key, mangaKey: mangaKey)
        json("/api/Series/volumes", query: [URLQueryItem(name: "seriesId", value: String(id))]) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let volumes = object as? [[String: Any]] ?? []
                var chapters: [Chapter] = []
                var order = 0
                for volume in volumes {
                    let volumeNumber = (volume["number"] as? Int).map(Float.init)
                    let chapterList = volume["chapters"] as? [[String: Any]] ?? []
                    for chapter in chapterList {
                        guard let chapterID = chapter["id"] as? Int else { continue }
                        let title = chapter["title"] as? String
                        let number = (chapter["number"] as? String).flatMap(Float.init)
                        chapters.append(Chapter(mangaID: mangaID, key: String(chapterID),
                                                title: title ?? "Chapter \(number.map { String($0) } ?? "")",
                                                volume: volumeNumber, number: number,
                                                sourceOrder: order))
                        order += 1
                    }
                }
                SourceCallback.finish(completion, .success(chapters.normalizedChapterOrder()))
            }
        }
    }

    // MARK: - Pages

    func pages(mangaKey: String, chapterKey: String,
               completion: @escaping (Result<[ChapterPage], Error>) -> Void) {
        guard let chapterID = Int(chapterKey) else {
            SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid chapter id.")))
            return
        }
        json("/api/Reader/chapter-info", query: [URLQueryItem(name: "chapterId", value: String(chapterID))]) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let object):
                let json = object as? [String: Any] ?? [:]
                let pageCount = json["pages"] as? Int ?? 0
                guard pageCount > 0 else {
                    SourceCallback.finish(completion, .failure(SourceError.parsing("Kavita reports no pages.")))
                    return
                }
                var pages: [ChapterPage] = []
                for index in 0..<pageCount {
                    guard var components = URLComponents(url: self.baseURL, resolvingAgainstBaseURL: false) else { continue }
                    let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
                    components.path = basePath + "/api/Reader/image"
                    components.queryItems = [URLQueryItem(name: "chapterId", value: String(chapterID)),
                                             URLQueryItem(name: "page", value: String(index)),
                                             URLQueryItem(name: "extractPdf", value: "false")]
                    guard let url = components.url else { continue }
                    pages.append(ChapterPage(index: index, resource: .remote(url, headers: self.authHeaders()), title: nil))
                }
                SourceCallback.finish(completion, .success(pages))
            }
        }
    }

    private func authHeaders() -> [String: String] {
        lock.lock()
        let token = self.token
        lock.unlock()
        return token.map { ["Authorization": "Bearer \($0)"] } ?? [:]
    }
}
