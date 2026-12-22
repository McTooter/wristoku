import Foundation
import ImageIO
import UIKit

/// Decodes images at display size instead of full resolution. This is the
/// single most important optimization on a Series 3 (512 MB RAM).
enum ImageDownsampler {
    static func downsample(data: Data, maxPixelSize: CGFloat, scale: CGFloat = 1) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize, scale: scale)
    }

    static func downsample(fileURL: URL, maxPixelSize: CGFloat, scale: CGFloat = 1) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize, scale: scale)
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: CGFloat, scale: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    /// Compresses a cover to a small JPEG for persistent storage.
    static func coverJPEG(from data: Data, maxPixelSize: CGFloat = 300) -> Data? {
        guard let image = downsample(data: data, maxPixelSize: maxPixelSize) else { return nil }
        return image.jpegData(compressionQuality: 0.8)
    }
}
