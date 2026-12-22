import Foundation

/// All on-disk locations used by the app.
enum FileStore {
    static let fileManager = FileManager.default

    static var supportDirectory: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static var cachesDirectory: URL {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    static var databaseURL: URL { supportDirectory.appendingPathComponent("AidokuWatch.sqlite") }
    static var coversDirectory: URL { supportDirectory.appendingPathComponent("Covers", isDirectory: true) }
    static var downloadsDirectory: URL { supportDirectory.appendingPathComponent("Downloads", isDirectory: true) }
    static var localLibraryDirectory: URL { supportDirectory.appendingPathComponent("LocalLibrary", isDirectory: true) }
    static var backupsDirectory: URL { supportDirectory.appendingPathComponent("Backups", isDirectory: true) }
    static var incomingDirectory: URL { supportDirectory.appendingPathComponent("Incoming", isDirectory: true) }
    static var pageCacheDirectory: URL { cachesDirectory.appendingPathComponent("Pages", isDirectory: true) }
    static var networkCacheDirectory: URL { cachesDirectory.appendingPathComponent("Network", isDirectory: true) }

    static func prepareDirectories() throws {
        let directories = [supportDirectory, coversDirectory, downloadsDirectory,
                           localLibraryDirectory, backupsDirectory, incomingDirectory,
                           pageCacheDirectory, networkCacheDirectory]
        for directory in directories {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        // Never back up data that can be re-downloaded or re-synced.
        for directory in [downloadsDirectory, pageCacheDirectory, networkCacheDirectory] {
            var url = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }

    static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = fileManager.enumerator(at: url,
                                                       includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    static func removeContents(of url: URL) {
        guard let contents = try? fileManager.contentsOfDirectory(at: url,
                                                                  includingPropertiesForKeys: nil) else { return }
        for item in contents {
            try? fileManager.removeItem(at: item)
        }
    }

    /// Free space in bytes that the app may use without risking eviction.
    static func availableDiskSpace() -> Int64 {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            return capacity
        }
        if let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let capacity = values.volumeAvailableCapacity {
            return Int64(capacity)
        }
        return 0
    }

    static func uniqueFileName() -> String {
        UUID().uuidString
    }
}
