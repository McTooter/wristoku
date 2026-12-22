import Foundation

/// Manifest describing one fully or partially downloaded chapter.
struct DownloadManifest: Codable {
    var mangaID: String
    var chapterID: String
    var mangaTitle: String
    var chapterTitle: String
    var sourceKey: String
    var pageFiles: [String]
    var savedAt: Date
    var totalBytes: Int64
    /// Indices of pages that are text (EPUB), not images.
    var textPages: [Int]?
}

/// Files for downloaded chapters.
///
/// Layout: Downloads/<hash(mangaID)>/<hash(chapterID)>/page-000.bin + manifest.json
final class DownloadStore {
    static let shared = DownloadStore()

    private let root = FileStore.downloadsDirectory
    private let manifestName = "manifest.json"
    private let fileManager = FileManager.default

    private init() {}

    func directory(mangaID: String, chapterID: String) -> URL {
        root
            .appendingPathComponent(StableHash.hex(mangaID), isDirectory: true)
            .appendingPathComponent(StableHash.hex(chapterID), isDirectory: true)
    }

    func manifestURL(mangaID: String, chapterID: String) -> URL {
        directory(mangaID: mangaID, chapterID: chapterID).appendingPathComponent(manifestName)
    }

    func manifest(mangaID: String, chapterID: String) -> DownloadManifest? {
        let url = manifestURL(mangaID: mangaID, chapterID: chapterID)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DownloadManifest.self, from: data)
    }

    func saveManifest(_ manifest: DownloadManifest) throws {
        let directory = self.directory(mangaID: manifest.mangaID, chapterID: manifest.chapterID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: directory.appendingPathComponent(manifestName), options: .atomic)
    }

    func hasDownload(mangaID: String, chapterID: String) -> Bool {
        manifest(mangaID: mangaID, chapterID: chapterID) != nil
    }

    func pageFile(mangaID: String, chapterID: String, index: Int) -> URL {
        directory(mangaID: mangaID, chapterID: chapterID)
            .appendingPathComponent(String(format: "page-%03d.bin", index))
    }

    func existingPageCount(mangaID: String, chapterID: String) -> Int {
        var count = 0
        while fileManager.fileExists(atPath: pageFile(mangaID: mangaID, chapterID: chapterID, index: count).path) {
            count += 1
        }
        return count
    }

    func chapterSize(mangaID: String, chapterID: String) -> Int64 {
        FileStore.directorySize(directory(mangaID: mangaID, chapterID: chapterID))
    }

    func delete(mangaID: String, chapterID: String) {
        try? fileManager.removeItem(at: directory(mangaID: mangaID, chapterID: chapterID))
        pruneEmptyMangaDirectory(mangaID: mangaID)
    }

    private func pruneEmptyMangaDirectory(mangaID: String) {
        let directory = root.appendingPathComponent(StableHash.hex(mangaID), isDirectory: true)
        if let contents = try? fileManager.contentsOfDirectory(atPath: directory.path), contents.isEmpty {
            try? fileManager.removeItem(at: directory)
        }
    }

    func deleteAll() {
        FileStore.removeContents(of: root)
    }

    func totalSize() -> Int64 {
        FileStore.directorySize(root)
    }

    func allManifests() -> [DownloadManifest] {
        var manifests: [DownloadManifest] = []
        guard let mangaDirectories = try? fileManager.contentsOfDirectory(at: root,
                                                                           includingPropertiesForKeys: nil) else { return [] }
        for mangaDirectory in mangaDirectories {
            guard let chapterDirectories = try? fileManager.contentsOfDirectory(at: mangaDirectory,
                                                                                 includingPropertiesForKeys: nil) else { continue }
            for chapterDirectory in chapterDirectories {
                let url = chapterDirectory.appendingPathComponent(manifestName)
                if let data = try? Data(contentsOf: url),
                   let manifest = try? JSONDecoder().decode(DownloadManifest.self, from: data) {
                    manifests.append(manifest)
                }
            }
        }
        return manifests.sorted { $0.savedAt > $1.savedAt }
    }

    /// Removes downloads for chapters that no longer exist in the library.
    func cleanupOrphans(existingChapterIDs: Set<String>) -> Int {
        var removed = 0
        for manifest in allManifests() where !existingChapterIDs.contains(manifest.chapterID) {
            delete(mangaID: manifest.mangaID, chapterID: manifest.chapterID)
            removed += 1
        }
        return removed
    }
}
