import Foundation

/// OPDS 1.x catalog source (Atom XML over HTTP).
///
/// Works with anything that exposes an OPDS catalog: Calibre's content server,
/// Komga (`/opds/v1.2`), Kavita (`/api/opds`), COPS and most public libraries.
/// Navigation entries open a sub-catalog; acquisition entries are readable
/// chapters (CBZ/ZIP archives, EPUB books or single images).
final class OPDSSource: MangaSource {
    let key: String
    let name: String
    let iconSystemName = "list.bullet.rectangle"
    let language = "en"

    var supportsSearch: Bool { true }
    var supportsPopular: Bool { true }
    var supportsLatest: Bool { true }

    private let baseURL: URL
    private let headers: [String: String]
    private let workQueue = DispatchQueue(label: "app.aidoku.opds", qos: .userInitiated)

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "bmp", "heic"]
    private static let archiveExtensions: Set<String> = ["cbz", "zip"]

    init(record: SourceRecord, password: String?) {
        key = record.key
        name = record.name
        baseURL = URL(string: record.baseURL ?? "") ?? URL(string: "http://localhost:8080")!
        if let username = record.username, !username.isEmpty, let password = password {
            headers = ["Authorization": HTTPClient.basicAuth(username: username, password: password)]
        } else {
            headers = [:]
        }
    }

    // MARK: - Feed model

    private struct Entry {
        let title: String
        let summary: String?
        let author: String?
        let coverURL: URL?
        let links: [(rel: String, href: URL, type: String)]

        /// A link to another catalog feed.
        var navigationURL: URL? {
            links.first {
                $0.rel == "subsection" || $0.rel == "section" || $0.type.contains("atom+xml")
            }?.href
        }

        /// A link to an actual file we can read.
        var acquisition: (href: URL, type: String)? {
            links.first {
                $0.rel.contains("acquisition") && !$0.type.contains("atom+xml")
            }.map { (href: $0.href, type: $0.type) }
        }
    }

    // MARK: - Browsing

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        loadFeed(url: baseURL, page: page) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let entries):
                let manga = entries.compactMap { self.manga(from: $0) }
                SourceCallback.finish(completion, .success(manga))
            }
        }
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        // OPDS feeds are usually already ordered newest first.
        popularManga(page: page, completion: completion)
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            SourceCallback.finish(completion, .success([]))
            return
        }
        searchTemplate { template in
            if let template = template,
               let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: template.replacingOccurrences(of: "{searchTerms}", with: encoded)) {
                self.loadFeed(url: url, page: page) { result in
                    switch result {
                    case .failure(let error):
                        SourceCallback.finish(completion, .failure(error))
                    case .success(let entries):
                        SourceCallback.finish(completion, .success(entries.compactMap { self.manga(from: $0) }))
                    }
                }
            } else {
                // No OpenSearch description: filter the catalog client-side.
                self.loadFeed(url: self.baseURL, page: page) { result in
                    switch result {
                    case .failure(let error):
                        SourceCallback.finish(completion, .failure(error))
                    case .success(let entries):
                        let needle = trimmed.lowercased()
                        let matches = entries.filter { $0.title.lowercased().contains(needle) }
                        SourceCallback.finish(completion, .success(matches.compactMap { self.manga(from: $0) }))
                    }
                }
            }
        }
    }

    private func manga(from entry: Entry) -> Manga? {
        // Prefer the readable file; navigation entries stay browsable.
        guard let target = entry.acquisition?.href ?? entry.navigationURL else { return nil }
        var manga = Manga(sourceKey: key, key: target.absoluteString, title: entry.title,
                          author: entry.author, summary: entry.summary)
        manga.coverURL = entry.coverURL
        return manga
    }

    /// Reads the root feed, follows the OpenSearch description link and
    /// returns its URL template (".../search?q={searchTerms}").
    private func searchTemplate(completion: @escaping (String?) -> Void) {
        HTTPClient.shared.get(baseURL, headers: headers) { result in
            guard case .success(let response) = result else {
                completion(nil)
                return
            }
            let text = Self.normalize(response.text)
            guard let link = TinyXML.openTags("link", in: text).first(where: {
                TinyXML.attribute("rel", in: $0) == "search"
                    && (TinyXML.attribute("type", in: $0) ?? "").contains("opensearch")
            }), let href = TinyXML.attribute("href", in: link),
               let url = URL(string: href, relativeTo: self.baseURL)?.absoluteURL else {
                completion(nil)
                return
            }
            HTTPClient.shared.get(url, headers: self.headers) { descriptionResult in
                guard case .success(let description) = descriptionResult else {
                    completion(nil)
                    return
                }
                let xml = Self.normalize(description.text)
                let template = TinyXML.openTags("Url", in: xml)
                    .compactMap { TinyXML.attribute("template", in: $0) }
                    .first { $0.contains("{searchTerms}") }
                completion(template)
            }
        }
    }

    /// Fetches a feed, walking `rel="next"` links for pages beyond the first.
    private func loadFeed(url: URL, page: Int,
                          completion: @escaping (Result<[Entry], Error>) -> Void) {
        HTTPClient.shared.get(url, headers: headers) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let response):
                let text = response.text
                if page > 1, let next = Self.nextURL(in: text, base: url) {
                    self.loadFeed(url: next, page: page - 1, completion: completion)
                } else if page > 1 {
                    completion(.success([]))
                } else {
                    completion(.success(Self.entries(in: text, base: url)))
                }
            }
        }
    }

    // MARK: - Details

    func mangaDetails(key mangaKey: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        guard let url = URL(string: mangaKey) else {
            SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid OPDS entry.")))
            return
        }
        if Self.fileExtension(for: url) != nil {
            let title = url.deletingPathExtension().lastPathComponent
            SourceCallback.finish(completion, .success(Manga(sourceKey: key, key: mangaKey, title: title)))
            return
        }
        HTTPClient.shared.get(url, headers: headers) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let response):
                let text = Self.normalize(response.text)
                let title = TinyXML.first("title", in: text) ?? url.lastPathComponent
                SourceCallback.finish(completion, .success(
                    Manga(sourceKey: self.key, key: mangaKey, title: title)))
            }
        }
    }

    // MARK: - Chapters

    func chapters(mangaKey: String, completion: @escaping (Result<[Chapter], Error>) -> Void) {
        guard let url = URL(string: mangaKey) else {
            SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid OPDS entry.")))
            return
        }
        let mangaID = MangaIdentity.make(sourceKey: key, mangaKey: mangaKey)

        // A direct file: one chapter.
        if Self.fileExtension(for: url) != nil {
            let chapter = Chapter(mangaID: mangaID, key: mangaKey,
                                  title: url.deletingPathExtension().lastPathComponent, sourceOrder: 0)
            SourceCallback.finish(completion, .success([chapter]))
            return
        }

        HTTPClient.shared.get(url, headers: headers) { result in
            switch result {
            case .failure(let error):
                SourceCallback.finish(completion, .failure(error))
            case .success(let response):
                let entries = Self.entries(in: response.text, base: url)
                let acquisitions = entries.compactMap { $0.acquisition }
                if acquisitions.isEmpty {
                    // Not a catalog after all: treat the URL itself as the file.
                    let chapter = Chapter(mangaID: mangaID, key: mangaKey,
                                          title: url.deletingPathExtension().lastPathComponent, sourceOrder: 0)
                    SourceCallback.finish(completion, .success([chapter]))
                    return
                }
                let chapters = entries.enumerated().compactMap { position, entry -> Chapter? in
                    guard let acquisition = entry.acquisition else { return nil }
                    return Chapter(mangaID: mangaID, key: acquisition.href.absoluteString,
                                   title: entry.title, language: self.language, sourceOrder: position)
                }
                SourceCallback.finish(completion, .success(chapters))
            }
        }
    }

    // MARK: - Pages

    func pages(mangaKey: String, chapterKey: String,
               completion: @escaping (Result<[ChapterPage], Error>) -> Void) {
        workQueue.async {
            guard let url = URL(string: chapterKey) else {
                SourceCallback.finish(completion, .failure(SourceError.parsing("Invalid OPDS file URL.")))
                return
            }
            self.ensureFile(url) { result in
                switch result {
                case .failure(let error):
                    SourceCallback.finish(completion, .failure(error))
                case .success(let local):
                    do {
                        let pages = try self.pages(in: local)
                        SourceCallback.finish(completion, .success(pages))
                    } catch {
                        SourceCallback.finish(completion, .failure(error))
                    }
                }
            }
        }
    }

    /// Downloads the file once; later reads reuse the copy in Incoming/.
    private func ensureFile(_ url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        let ext = Self.fileExtension(for: url) ?? "bin"
        let destination = FileStore.incomingDirectory
            .appendingPathComponent("opds-" + StableHash.hex(url.absoluteString) + "." + ext)
        if FileManager.default.fileExists(atPath: destination.path) {
            completion(.success(destination))
            return
        }
        HTTPClient.shared.download(url, headers: headers, to: destination, completion: completion)
    }

    private func pages(in local: URL) throws -> [ChapterPage] {
        let ext = local.pathExtension.lowercased()

        if ext == "epub" {
            let parser = try EPUBParser(url: local)
            let book = try parser.parse()
            let text = book.chapters.compactMap { try? parser.text(for: $0) }.joined(separator: "\n\n")
            let chunks = EPUBParser.paginate(text)
            guard !chunks.isEmpty else { throw SourceError.parsing("This EPUB has no text.") }
            return chunks.enumerated().map { index, chunk in
                ChapterPage(index: index, resource: .text(chunk),
                            title: chunks.count > 1 ? "Part \(index + 1)" : book.title)
            }
        }

        if Self.archiveExtensions.contains(ext) {
            return try archivePages(local)
        }

        if Self.imageExtensions.contains(ext) {
            return [ChapterPage(index: 0, resource: .file(local), title: local.lastPathComponent)]
        }

        // Unknown extension: sniff the bytes.
        let data = try? Data(contentsOf: local, options: .mappedIfSafe)
        if let data = data, data.starts(with: [0x50, 0x4B]) {
            return try archivePages(local)
        }
        if let data = data, data.starts(with: [0xFF, 0xD8]) || data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return [ChapterPage(index: 0, resource: .file(local), title: local.lastPathComponent)]
        }
        throw SourceError.unsupported("This OPDS entry")
    }

    private func archivePages(_ url: URL) throws -> [ChapterPage] {
        let archive = try ZipArchive(url: url)
        let entries = archive.imageEntries()
        guard !entries.isEmpty else { throw SourceError.parsing("No images in this archive.") }
        return entries.enumerated().map { index, entry in
            ChapterPage(index: index,
                        resource: .archive(archiveURL: url, entryName: entry.name),
                        title: ZipArchive.pageTitle(for: entry.name))
        }
    }

    // MARK: - Parsing helpers

    /// Strips namespace prefixes so the flat scanner sees plain `<entry>`.
    private static func normalize(_ xml: String) -> String {
        var text = xml
        for prefix in ["atom:", "dc:", "opds:", "dcterms:"] {
            text = text.replacingOccurrences(of: "<" + prefix, with: "<")
            text = text.replacingOccurrences(of: "</" + prefix, with: "</")
        }
        return text
    }

    private static func entries(in xml: String, base: URL) -> [Entry] {
        let text = normalize(xml)
        var entries: [Entry] = []
        var cursor = text.startIndex
        while let open = text.range(of: "<entry", range: cursor..<text.endIndex) {
            let after = text[open.upperBound...]
            guard let first = after.first, first == ">" || first == " " else {
                cursor = open.upperBound
                continue
            }
            guard let openEnd = text[open.lowerBound...].firstIndex(of: ">"),
                  let close = text.range(of: "</entry>", range: openEnd..<text.endIndex) else {
                break
            }
            let body = String(text[open.lowerBound..<close.upperBound])
            entries.append(parseEntry(body, base: base))
            cursor = close.upperBound
        }
        return entries
    }

    private static func parseEntry(_ body: String, base: URL) -> Entry {
        let title = TinyXML.first("title", in: body)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = TinyXML.first("summary", in: body) ?? TinyXML.first("content", in: body)
        let author = TinyXML.first("name", in: body)
        var links: [(rel: String, href: URL, type: String)] = []
        var cover: URL?
        for tag in TinyXML.openTags("link", in: body) {
            guard let href = TinyXML.attribute("href", in: tag),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL else { continue }
            let rel = TinyXML.attribute("rel", in: tag) ?? ""
            let type = TinyXML.attribute("type", in: tag) ?? ""
            links.append((rel: rel, href: url, type: type))
            if cover == nil, rel.contains("opds-spec.org/image") || rel == "thumbnail" {
                cover = url
            }
        }
        return Entry(title: (title?.isEmpty ?? true) ? "Untitled" : (title ?? "Untitled"),
                     summary: summary, author: author, coverURL: cover, links: links)
    }

    private static func nextURL(in xml: String, base: URL) -> URL? {
        let text = normalize(xml)
        for tag in TinyXML.openTags("link", in: text) where TinyXML.attribute("rel", in: tag) == "next" {
            if let href = TinyXML.attribute("href", in: tag),
               let url = URL(string: href, relativeTo: base)?.absoluteURL {
                return url
            }
        }
        return nil
    }

    private static func fileExtension(for url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) || archiveExtensions.contains(ext) || ext == "epub" {
            return ext
        }
        return nil
    }
}
