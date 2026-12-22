import Foundation

/// Reads manga stored on the watch: CBZ archives, EPUB books and image folders
/// under `Application Support/LocalLibrary`.
final class LocalFileSource: MangaSource {
    let key: String
    let name = "Local Files"
    let iconSystemName = "folder"
    let language = "en"

    var supportsSearch: Bool { true }
    var supportsPopular: Bool { true }
    var supportsLatest: Bool { true }

    private let root: URL
    private let workQueue = DispatchQueue(label: "app.aidoku.local-source", qos: .userInitiated)

    init(key: String) {
        self.key = key
        self.root = FileStore.localLibraryDirectory
    }

    private struct Series {
        let url: URL
        let title: String
        var key: String { url.lastPathComponent }
        var isArchive: Bool { ["cbz", "epub"].contains(url.pathExtension.lowercased()) }
    }

    // MARK: - Discovery

    private func seriesList() -> [Series] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])) ?? []
        return contents.compactMap { url -> Series? in
            let ext = url.pathExtension.lowercased()
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory { return Series(url: url, title: Self.displayTitle(url.lastPathComponent)) }
            if ext == "cbz" || ext == "epub" {
                return Series(url: url, title: Self.displayTitle(url.deletingPathExtension().lastPathComponent))
            }
            return nil
        }.sorted { ZipArchive.naturalCompare($0.title, $1.title) }
    }

    private func series(for mangaKey: String) -> Series? {
        seriesList().first { $0.key == mangaKey }
    }

    private static func displayTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ")
           .replacingOccurrences(of: "-", with: " ")
           .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Browsing

    func popularManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        workQueue.async {
            let all = self.seriesList().map { self.lightweightManga($0) }
            SourceCallback.finish(completion, .success(Self.paginate(all, page: page)))
        }
    }

    func latestManga(page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        workQueue.async {
            let sorted = self.seriesList().sorted { lhs, rhs in
                let left = (try? lhs.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? rhs.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }.map { self.lightweightManga($0) }
            SourceCallback.finish(completion, .success(Self.paginate(sorted, page: page)))
        }
    }

    func searchManga(query: String, page: Int, completion: @escaping (Result<[Manga], Error>) -> Void) {
        workQueue.async {
            let needle = query.lowercased()
            let matches = self.seriesList()
                .filter { $0.title.lowercased().contains(needle) }
                .map { self.lightweightManga($0) }
            SourceCallback.finish(completion, .success(Self.paginate(matches, page: page)))
        }
    }

    private static func paginate(_ items: [Manga], page: Int) -> [Manga] {
        let pageSize = 40
        let start = max(0, (page - 1) * pageSize)
        guard start < items.count else { return [] }
        return Array(items[start..<min(items.count, start + pageSize)])
    }

    private func lightweightManga(_ series: Series) -> Manga {
        Manga(sourceKey: key, key: series.key, title: series.title)
    }

    // MARK: - Details

    func mangaDetails(key mangaKey: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        workQueue.async {
            guard let series = self.series(for: mangaKey) else {
                SourceCallback.finish(completion, .failure(SourceError.notFound))
                return
            }
            var manga = Manga(sourceKey: self.key, key: series.key, title: series.title)
            let ext = series.url.pathExtension.lowercased()

            if ext == "cbz" {
                if let archive = try? ZipArchive(url: series.url) {
                    if let entry = archive.entries.first(where: { $0.name.lowercased() == "comicinfo.xml" }),
                       let data = try? archive.data(for: entry) {
                        self.apply(ComicInfo.parse(data), to: &manga)
                    }
                    if let first = archive.imageEntries().first,
                       let data = try? archive.data(for: first),
                       let cover = ImageDownsampler.coverJPEG(from: data) {
                        manga.coverPath = self.storeCover(cover, series: series)
                    }
                }
            } else if ext == "epub" {
                if let parser = try? EPUBParser(url: series.url), let book = try? parser.parse() {
                    manga.title = book.title
                    manga.author = book.author
                    manga.summary = book.summary
                    manga.viewer = .text
                    if let coverEntry = book.coverEntry,
                       let data = parser.imageData(at: coverEntry),
                       let cover = ImageDownsampler.coverJPEG(from: data) {
                        manga.coverPath = self.storeCover(cover, series: series)
                    }
                }
            } else {
                let comicInfo = series.url.appendingPathComponent("ComicInfo.xml")
                if let data = try? Data(contentsOf: comicInfo) {
                    self.apply(ComicInfo.parse(data), to: &manga)
                }
                var coverData: Data?
                if let first = self.imageFiles(in: series.url).first {
                    coverData = try? Data(contentsOf: first, options: .mappedIfSafe)
                } else {
                    // A folder of CBZs: use the first page of the first archive as the cover.
                    let children = (try? FileManager.default.contentsOfDirectory(
                        at: series.url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                    if let cbz = children.first(where: { $0.pathExtension.lowercased() == "cbz" }),
                       let archive = try? ZipArchive(url: cbz),
                       let first = archive.imageEntries().first {
                        coverData = try? archive.data(for: first)
                    }
                }
                if let data = coverData, let cover = ImageDownsampler.coverJPEG(from: data) {
                    manga.coverPath = self.storeCover(cover, series: series)
                }
            }
            SourceCallback.finish(completion, .success(manga))
        }
    }

    private func apply(_ metadata: ComicMetadata, to manga: inout Manga) {
        if let series = metadata.series, !series.isEmpty { manga.title = series }
        else if let title = metadata.title, !title.isEmpty { manga.title = title }
        manga.author = metadata.writer
        manga.artist = metadata.artist
        manga.summary = metadata.summary
        manga.genres = metadata.genres
    }

    private func storeCover(_ jpeg: Data, series: Series) -> String? {
        let fileName = StableHash.hex(key + "|" + series.key) + ".jpg"
        let url = FileStore.coversDirectory.appendingPathComponent(fileName)
        do {
            try jpeg.write(to: url, options: .atomic)
            return fileName
        } catch {
            Log.error("cover write failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Chapters

    func chapters(mangaKey: String, completion: @escaping (Result<[Chapter], Error>) -> Void) {
        workQueue.async {
            guard let series = self.series(for: mangaKey) else {
                SourceCallback.finish(completion, .failure(SourceError.notFound))
                return
            }
            let mangaID = MangaIdentity.make(sourceKey: self.key, mangaKey: series.key)
            var chapters: [Chapter] = []
            let ext = series.url.pathExtension.lowercased()

            if ext == "epub" {
                if let parser = try? EPUBParser(url: series.url), let book = try? parser.parse() {
                    chapters = book.chapters.enumerated().map { index, info in
                        Chapter(mangaID: mangaID, key: info.id, title: info.title,
                                language: book.language ?? "en", sourceOrder: index)
                    }
                }
            } else if ext == "cbz" {
                chapters = [Chapter(mangaID: mangaID, key: "archive",
                                    title: series.title, sourceOrder: 0)]
            } else {
                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: series.url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles])) ?? []
                var order = 0
                for url in contents.sorted(by: { ZipArchive.naturalCompare($0.lastPathComponent, $1.lastPathComponent) }) {
                    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    let childExt = url.pathExtension.lowercased()
                    if isDirectory {
                        if !self.imageFiles(in: url).isEmpty {
                            chapters.append(Chapter(mangaID: mangaID, key: "dir:\(url.lastPathComponent)",
                                                    title: Self.displayTitle(url.lastPathComponent),
                                                    sourceOrder: order))
                            order += 1
                        }
                    } else if childExt == "cbz" {
                        chapters.append(Chapter(mangaID: mangaID, key: "file:\(url.lastPathComponent)",
                                                title: Self.displayTitle(url.deletingPathExtension().lastPathComponent),
                                                sourceOrder: order))
                        order += 1
                    } else if childExt == "epub" {
                        chapters.append(Chapter(mangaID: mangaID, key: "file:\(url.lastPathComponent)",
                                                title: Self.displayTitle(url.deletingPathExtension().lastPathComponent),
                                                sourceOrder: order))
                        order += 1
                    }
                }
                if chapters.isEmpty && !self.imageFiles(in: series.url).isEmpty {
                    chapters = [Chapter(mangaID: mangaID, key: "dir:.", title: series.title, sourceOrder: 0)]
                }
            }

            if chapters.isEmpty {
                SourceCallback.finish(completion, .failure(SourceError.parsing("No readable chapters found.")))
            } else {
                SourceCallback.finish(completion, .success(chapters))
            }
        }
    }

    // MARK: - Pages

    func pages(mangaKey: String, chapterKey: String,
               completion: @escaping (Result<[ChapterPage], Error>) -> Void) {
        workQueue.async {
            guard let series = self.series(for: mangaKey) else {
                SourceCallback.finish(completion, .failure(SourceError.notFound))
                return
            }
            let ext = series.url.pathExtension.lowercased()
            do {
                var pages: [ChapterPage] = []

                if ext == "epub" {
                    let parser = try EPUBParser(url: series.url)
                    let book = try parser.parse()
                    guard let chapter = book.chapters.first(where: { $0.id == chapterKey }) else {
                        throw SourceError.notFound
                    }
                    let text = try parser.text(for: chapter)
                    let chunks = EPUBParser.paginate(text)
                    if chunks.isEmpty {
                        throw SourceError.parsing("This chapter has no text.")
                    }
                    pages = chunks.enumerated().map { index, chunk in
                        ChapterPage(index: index, resource: .text(chunk),
                                    title: chunks.count > 1 ? "\(chapter.title) \(index + 1)/\(chunks.count)" : chapter.title)
                    }
                } else if ext == "cbz" {
                    pages = try self.archivePages(url: series.url)
                } else if chapterKey.hasPrefix("file:") {
                    let name = String(chapterKey.dropFirst("file:".count))
                    let url = series.url.appendingPathComponent(name)
                    if url.pathExtension.lowercased() == "epub" {
                        let parser = try EPUBParser(url: url)
                        let book = try parser.parse()
                        let text = book.chapters.compactMap { try? parser.text(for: $0) }.joined(separator: "\n\n")
                        let chunks = EPUBParser.paginate(text)
                        pages = chunks.enumerated().map { index, chunk in
                            ChapterPage(index: index, resource: .text(chunk), title: "Part \(index + 1)")
                        }
                    } else {
                        pages = try self.archivePages(url: url)
                    }
                } else if chapterKey.hasPrefix("dir:") {
                    let name = String(chapterKey.dropFirst("dir:".count))
                    let directory = name == "." ? series.url : series.url.appendingPathComponent(name)
                    let files = self.imageFiles(in: directory)
                    guard !files.isEmpty else { throw SourceError.parsing("No images in this chapter.") }
                    pages = files.enumerated().map { index, url in
                        ChapterPage(index: index, resource: .file(url), title: url.lastPathComponent)
                    }
                } else {
                    throw SourceError.parsing("Unknown chapter.")
                }

                if pages.isEmpty { throw SourceError.parsing("No pages found.") }
                SourceCallback.finish(completion, .success(pages))
            } catch {
                SourceCallback.finish(completion, .failure(error))
            }
        }
    }

    private func archivePages(url: URL) throws -> [ChapterPage] {
        let archive = try ZipArchive(url: url)
        let entries = archive.imageEntries()
        guard !entries.isEmpty else { throw SourceError.parsing("No images in archive.") }
        return entries.enumerated().map { index, entry in
            ChapterPage(index: index,
                        resource: .archive(archiveURL: url, entryName: entry.name),
                        title: ZipArchive.pageTitle(for: entry.name))
        }
    }

    // MARK: - Files

    private func imageFiles(in directory: URL) -> [URL] {
        let extensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic", "bmp"]
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles])) ?? []
        return contents.filter {
            extensions.contains($0.pathExtension.lowercased())
        }.sorted {
            ZipArchive.naturalCompare($0.lastPathComponent, $1.lastPathComponent)
        }
    }

    /// Copies an imported file (CBZ/EPUB) into the local library.
    @discardableResult
    static func importFile(from url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard ext == "cbz" || ext == "epub" else { return false }
        let destination = FileStore.localLibraryDirectory.appendingPathComponent(url.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            return true
        } catch {
            Log.error("local import failed: \(error.localizedDescription)")
            return false
        }
    }
}
