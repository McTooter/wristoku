import Foundation
import UIKit

/// Cancellable image load. Cancelling a remote request aborts URLSession;
/// local work checks the flag before delivering.
final class ImageRequest {
    private let lock = NSLock()
    private var cancelled = false
    private var task: URLSessionDataTask?

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    fileprivate func attach(_ task: URLSessionDataTask?) {
        lock.lock()
        self.task = task
        let cancelled = self.cancelled
        lock.unlock()
        if cancelled { task?.cancel() }
    }
}

/// Two-level image cache (memory + disk) with on-the-fly downsampling.
///
/// Understands all three page shapes (remote URL, local file, ZIP entry), so the
/// reader and cover views use exactly one loading path.
final class ImageCacheManager {
    static let shared = ImageCacheManager()

    private let memory = NSCache<NSString, UIImage>()
    private let decodeQueue = DispatchQueue(label: "app.aidoku.image.decode", qos: .userInitiated,
                                           attributes: .concurrent)
    private let archiveQueue = DispatchQueue(label: "app.aidoku.image.archive")
    private var archives: [String: ZipArchive] = [:]
    private var archiveOrder: [String] = []

    private init() {
        memory.totalCostLimit = Platform.isLowMemoryDevice ? 20 * 1_000_000 : 48 * 1_000_000
        memory.countLimit = Platform.isLowMemoryDevice ? 12 : 30
    }

    // MARK: - Keys

    private static func identity(_ resource: PageResource) -> String? {
        switch resource {
        case .remote(let url, _): return "r:" + url.absoluteString
        case .file(let url): return "f:" + url.path
        case .archive(let archiveURL, let entry): return "z:" + archiveURL.path + "#" + entry
        case .text: return nil
        }
    }

    private static func cacheKey(_ resource: PageResource, maxPixel: CGFloat) -> String? {
        guard let identity = identity(resource) else { return nil }
        return identity + "@\(Int(maxPixel))"
    }

    private static func diskKey(_ resource: PageResource) -> String? {
        switch resource {
        case .remote(let url, _): return StableHash.hex("remote:" + url.absoluteString)
        case .archive(let archiveURL, let entry): return StableHash.hex("archive:" + archiveURL.path + "#" + entry)
        case .file: return nil
        case .text: return nil
        }
    }

    private func diskURL(_ hash: String) -> URL {
        FileStore.pageCacheDirectory.appendingPathComponent(hash + ".bin")
    }

    // MARK: - Public API

    func cachedImage(for resource: PageResource, targetSize: CGSize) -> UIImage? {
        let maxPixel = Self.maxPixelSize(for: targetSize)
        guard let key = Self.cacheKey(resource, maxPixel: maxPixel) else { return nil }
        return memory.object(forKey: key as NSString)
    }

    @discardableResult
    func load(_ resource: PageResource, targetSize: CGSize,
              completion: @escaping (UIImage?) -> Void) -> ImageRequest {
        let request = ImageRequest()
        let maxPixel = Self.maxPixelSize(for: targetSize)

        guard let key = Self.cacheKey(resource, maxPixel: maxPixel) else {
            DispatchQueue.main.async { completion(nil) }
            return request
        }
        if let cached = memory.object(forKey: key as NSString) {
            DispatchQueue.main.async { completion(cached) }
            return request
        }

        switch resource {
        case .text:
            DispatchQueue.main.async { completion(nil) }
        case .file(let url):
            decodeQueue.async {
                let image = autoreleasepool { ImageDownsampler.downsample(fileURL: url, maxPixelSize: maxPixel) }
                self.finish(image, key: key, request: request, completion: completion)
            }
        case .archive, .remote:
            if let hash = Self.diskKey(resource), FileManager.default.fileExists(atPath: diskURL(hash).path) {
                let url = diskURL(hash)
                decodeQueue.async {
                    let image: UIImage? = autoreleasepool {
                        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
                        return ImageDownsampler.downsample(data: data, maxPixelSize: maxPixel)
                    }
                    self.finish(image, key: key, request: request, completion: completion)
                }
            } else if case .archive(let archiveURL, let entry) = resource {
                archiveQueue.async {
                    let data = try? self.archiveData(archiveURL: archiveURL, entryName: entry)
                    if let data = data, let hash = Self.diskKey(resource) {
                        try? data.write(to: self.diskURL(hash), options: .atomic)
                    }
                    self.decodeQueue.async {
                        let image = autoreleasepool {
                            data.flatMap { ImageDownsampler.downsample(data: $0, maxPixelSize: maxPixel) }
                        }
                        self.finish(image, key: key, request: request, completion: completion)
                    }
                }
            } else if case .remote(let url, let headers) = resource {
                let task = HTTPClient.shared.get(url, headers: headers) { result in
                    guard !request.isCancelled else { return }
                    switch result {
                    case .failure(let error):
                        Log.error("image load failed: \(error.localizedDescription)")
                        DispatchQueue.main.async { completion(nil) }
                    case .success(let response):
                        if let hash = Self.diskKey(resource) {
                            try? response.data.write(to: self.diskURL(hash), options: .atomic)
                        }
                        self.decodeQueue.async {
                            let image = autoreleasepool {
                                ImageDownsampler.downsample(data: response.data, maxPixelSize: maxPixel)
                            }
                            self.finish(image, key: key, request: request, completion: completion)
                        }
                    }
                }
                request.attach(task)
            }
        }
        return request
    }

    private func finish(_ image: UIImage?, key: String, request: ImageRequest,
                        completion: @escaping (UIImage?) -> Void) {
        guard !request.isCancelled else { return }
        if let image = image {
            let cost = Int(image.size.width * image.size.height * 4)
            memory.setObject(image, forKey: key as NSString, cost: cost)
        }
        DispatchQueue.main.async { completion(image) }
    }

    private static func maxPixelSize(for targetSize: CGSize) -> CGFloat {
        let scale = Platform.screenScale
        return max(64, max(targetSize.width, targetSize.height) * scale)
    }

    // MARK: - Archives

    /// Must run on `archiveQueue`; keeps at most two archives open.
    private func archiveData(archiveURL: URL, entryName: String) throws -> Data {
        let key = archiveURL.path
        let archive: ZipArchive
        if let existing = archives[key] {
            archive = existing
            // Real LRU order: a cache hit moves the archive to the end.
            archiveOrder.removeAll { $0 == key }
            archiveOrder.append(key)
        } else {
            archive = try ZipArchive(url: archiveURL)
            archives[key] = archive
            archiveOrder.append(key)
            while archiveOrder.count > 2 {
                let oldest = archiveOrder.removeFirst()
                archives.removeValue(forKey: oldest)
            }
        }
        guard let entry = archive.entry(named: entryName) else {
            throw ZipError.entryNotFound(entryName)
        }
        return try archive.data(for: entry)
    }

    // MARK: - Maintenance

    func purgeMemory() {
        memory.removeAllObjects()
    }

    func trimDiskCache(limitBytes: Int64? = nil) {
        let limit = limitBytes ?? SettingsManager.shared.settings.cacheLimitBytes
        let directory = FileStore.pageCacheDirectory
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                       includingPropertiesForKeys: keys) else { return }
        var items: [(url: URL, date: Date, size: Int64)] = []
        var total: Int64 = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)),
                  let size = values.fileSize else { continue }
            items.append((file, values.contentModificationDate ?? .distantPast, Int64(size)))
            total += Int64(size)
        }
        guard total > limit else { return }
        for item in items.sorted(by: { $0.date < $1.date }) {
            try? FileManager.default.removeItem(at: item.url)
            total -= item.size
            if total <= limit { break }
        }
    }

    func clearDiskCache() {
        FileStore.removeContents(of: FileStore.pageCacheDirectory)
    }

    var diskCacheSize: Int64 {
        FileStore.directorySize(FileStore.pageCacheDirectory)
    }
}
