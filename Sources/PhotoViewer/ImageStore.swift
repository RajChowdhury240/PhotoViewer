import AppKit
import Foundation
import ImageIO

/// Background image decoding with in-memory caches for thumbnails and full-size photos.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    private let thumbnails = NSCache<NSURL, NSImage>()
    private let fullImages = NSCache<NSURL, NSImage>()
    private let lock = NSLock()
    private var thumbnailTasks: [URL: Task<ImageResult, Never>] = [:]
    private var fullImageTasks: [URL: Task<ImageResult, Never>] = [:]

    private init() {
        thumbnails.countLimit = 900
        thumbnails.totalCostLimit = 300 * 1024 * 1024
        fullImages.countLimit = 10
        fullImages.totalCostLimit = 512 * 1024 * 1024
    }

    // MARK: Synchronous cache lookups

    func cachedThumbnail(for url: URL) -> NSImage? {
        thumbnails.object(forKey: url as NSURL)
    }

    func cachedFullImage(for url: URL) -> NSImage? {
        fullImages.object(forKey: url as NSURL)
    }

    // MARK: Thumbnails

    func thumbnail(for url: URL, maxPixelSize: CGFloat = 720) async -> NSImage? {
        let key = url as NSURL
        if let cached = thumbnails.object(forKey: key) {
            return cached
        }

        let task: Task<ImageResult, Never> = lock.withLock {
            if let existing = thumbnailTasks[url] { return existing }
            let created = Task.detached(priority: .userInitiated) {
                ImageResult(image: Self.makeThumbnail(url: url, maxPixelSize: maxPixelSize))
            }
            thumbnailTasks[url] = created
            return created
        }

        let image = await task.value.image
        lock.withLock { thumbnailTasks[url] = nil }

        if let image {
            thumbnails.setObject(image, forKey: key, cost: Self.estimatedCost(of: image))
        }
        return image
    }

    // MARK: Full-size images

    func fullImage(for url: URL) async -> NSImage? {
        let key = url as NSURL
        if let cached = fullImages.object(forKey: key) {
            return cached
        }

        let task: Task<ImageResult, Never> = lock.withLock {
            if let existing = fullImageTasks[url] { return existing }
            let created = Task.detached(priority: .userInitiated) {
                ImageResult(image: Self.makeFullImage(url: url))
            }
            fullImageTasks[url] = created
            return created
        }

        let image = await task.value.image
        lock.withLock { fullImageTasks[url] = nil }

        if let image {
            fullImages.setObject(image, forKey: key, cost: Self.estimatedCost(of: image))
        }
        return image
    }

    // MARK: Decoding

    private static func makeThumbnail(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let size = NSSize(width: cgImage.width, height: cgImage.height)
        return NSImage(cgImage: cgImage, size: size)
    }

    private static func makeFullImage(url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }

        // Ask ImageIO for an oriented, fully decoded image at (at most) its native size.
        // This applies EXIF orientation and keeps the heavy decoding off the main thread.
        var maxPixelSize: CGFloat = 16_384
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
            let longest = max(width, height)
            if longest > 0 {
                maxPixelSize = CGFloat(longest)
            }
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let size = NSSize(width: cgImage.width, height: cgImage.height)
            return NSImage(cgImage: cgImage, size: size)
        }

        // Fallback for formats ImageIO can read but not thumbnail (rare).
        return NSImage(contentsOf: url)
    }

    private static func estimatedCost(of image: NSImage) -> Int {
        let width = max(1, Int(image.size.width))
        let height = max(1, Int(image.size.height))
        return width * height * 4
    }
}

private struct ImageResult: @unchecked Sendable {
    let image: NSImage?
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
