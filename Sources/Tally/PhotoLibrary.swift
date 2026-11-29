import AppKit

/// Progress photos: the image cache, the file-name scheme, compression and delete.
/// The bytes live behind `Persistence`. A photo is named `<dayKey>_<id8>.jpg`,
/// e.g. `2026-11-29_75000000.jpg` (day key, then the first 8 characters of the habit id).
final class PhotoLibrary {
    private let persistence: any Persistence
    private var cache: [String: NSImage] = [:]
    init(_ persistence: any Persistence) { self.persistence = persistence }

    static func fileName(dayKey: String, habit: UUID) -> String { "\(dayKey)_\(habit.uuidString.prefix(8)).jpg" }

    /// Compresses and stores the image. Returns the file name to put in the day log.
    /// If compression fails, nothing is written and the original image is cached (it shows until restart).
    func add(_ image: NSImage, dayKey: String, habit: UUID) -> String {
        let name = Self.fileName(dayKey: dayKey, habit: habit)
        if let c = compressedJPEG(image) {
            persistence.writePhoto(c.data, name: name)
            cache[name] = c.image
        } else {
            cache[name] = image
        }
        return name
    }

    /// Cached image, else read from the adapter. A missing file gives nil and is not cached,
    /// so a file that appears later is found.
    func image(named name: String) -> NSImage? {
        if let img = cache[name] { return img }
        let img = persistence.readPhoto(name)
        cache[name] = img
        return img
    }

    func remove(_ name: String) { persistence.deletePhoto(name); cache[name] = nil }
    func removeAll() { persistence.deleteAllPhotos(); cache = [:] }

    /// Puts an image in the cache only (nothing is written). For sample data and previews.
    func preload(_ image: NSImage, named name: String) { cache[name] = image }
}

/// Downscale so the long edge is at most `maxSide` px, then encode as JPEG.
func compressedJPEG(_ image: NSImage, maxSide: CGFloat = 2048, quality: Double = 0.8) -> (data: Data, image: NSImage)? {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let w = CGFloat(cg.width), h = CGFloat(cg.height)
    let scale = min(1, maxSide / max(w, h))
    let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    ctx.setFillColor(.white)
    ctx.fill(CGRect(origin: .zero, size: size))
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(origin: .zero, size: size))
    guard let out = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: quality]) else { return nil }
    return (data, NSImage(cgImage: out, size: size))
}
