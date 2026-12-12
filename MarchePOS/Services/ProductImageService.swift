import ImageIO
import SwiftData
import UIKit

/// Photos picked from the library are 12 to 48 megapixels. Stored as is, each one weighs
/// several MB in the database and in iCloud, and was decoded at full size every time the
/// register redrew a tile (that is, on every tap). Photos are now shrunk before being
/// stored, and grids show a small cached version.
enum ProductImageService {
    /// Longest side, in pixels, of a stored product photo or shop logo.
    static let storedMaxPixelSize: CGFloat = 1024
    /// Longest side, in pixels, of the version shown in grids and lists.
    static let thumbnailMaxPixelSize: CGFloat = 600

    private static let thumbnails: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    /// Shrunk JPEG ready to be stored, or nil when the data is not an image.
    static func preparedForStorage(
        _ data: Data,
        maxPixelSize: CGFloat = storedMaxPixelSize,
        quality: CGFloat = 0.8
    ) -> Data? {
        downsample(data, maxPixelSize: maxPixelSize)?.jpegData(compressionQuality: quality)
    }

    /// Small decoded photo of the product, kept in memory so tiles are not decoded again
    /// on every redraw. Nil when the product has no (readable) photo.
    static func thumbnail(for product: Product) -> UIImage? {
        guard let data = product.imageData else { return nil }
        // The byte count changes when the photo is replaced, which drops the old entry.
        let key = "\(product.id.uuidString)-\(data.count)" as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        guard let image = downsample(data, maxPixelSize: thumbnailMaxPixelSize) else { return nil }
        thumbnails.setObject(image, forKey: key)
        return image
    }

    /// Decodes straight to the target size (never larger than the original) and applies
    /// the photo's orientation.
    static func downsample(_ data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private static let legacyMigrationKey = "kiosko.didOptimizeLegacyPhotos.v1"

    /// One-time migration shrinking any full-resolution photos already saved in SwiftData
    /// or `AppSettings.shopLogoData` before `preparedForStorage` was introduced.
    @MainActor
    @discardableResult
    static func migrateOversizedPhotosIfNeeded(
        in context: ModelContext,
        settings: AppSettings? = nil,
        byteThreshold: Int = 450_000,
        force: Bool = false
    ) -> Int {
        if !force && UserDefaults.standard.bool(forKey: legacyMigrationKey) {
            return 0
        }

        var migratedCount = 0
        if let products = try? context.fetch(FetchDescriptor<Product>()) {
            for product in products {
                guard let raw = product.imageData, raw.count > byteThreshold else { continue }
                if let shrunk = preparedForStorage(raw), shrunk.count < raw.count {
                    product.imageData = shrunk
                    migratedCount += 1
                }
            }
            if migratedCount > 0 {
                try? context.save()
            }
        }

        if let settings,
           let rawLogo = settings.shopLogoData,
           rawLogo.count > byteThreshold,
           let shrunkLogo = preparedForStorage(rawLogo),
           shrunkLogo.count < rawLogo.count {
            settings.shopLogoData = shrunkLogo
            migratedCount += 1
        }

        if !force {
            UserDefaults.standard.set(true, forKey: legacyMigrationKey)
        }
        return migratedCount
    }
}
