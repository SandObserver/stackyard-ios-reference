import ImageIO
import UIKit

/// Decodes pictures off the main thread, no larger than they are drawn.
nonisolated enum ImageDecoding {
    @concurrent static func image(_ data: Data, longSide: CGFloat) async -> UIImage? {
        thumbnail(data, longSide: longSide)
    }

    @concurrent static func png(_ image: UIImage) async -> Data? {
        image.pngData()
    }

    static func thumbnail(_ data: Data, longSide: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(longSide.rounded(.up))),
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: picture)
    }
}
