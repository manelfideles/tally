import AppKit

/// Local files only: ~/Library/Application Support/Tally/
///   data.json         the challenge (atomic writes)
///   data.backup.json  the previous good save
///   photos/*.jpg      progress photos, max 2048 px, JPEG quality 0.8
/// Set TALLY_DATA_DIR to use another folder (handy for testing).
struct DiskPersistence: Persistence {
    let dir: URL
    var dataURL: URL { dir.appendingPathComponent("data.json") }
    var backupURL: URL { dir.appendingPathComponent("data.backup.json") }
    var photosDir: URL { dir.appendingPathComponent("photos", isDirectory: true) }
    var isDurable: Bool { true }

    init(dir: URL? = nil) {
        if let dir {
            self.dir = dir
        } else if let env = ProcessInfo.processInfo.environment["TALLY_DATA_DIR"] {
            self.dir = URL(fileURLWithPath: env, isDirectory: true)
        } else {
            self.dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Tally", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: photosDir, withIntermediateDirectories: true)
    }

    // MARK: data

    func load() -> TallyData? {
        decode(dataURL) ?? decode(backupURL)
    }

    func save(_ data: TallyData) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let bytes = try? enc.encode(data) else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: dataURL.path) {
            try? fm.removeItem(at: backupURL)
            try? fm.copyItem(at: dataURL, to: backupURL)
        }
        try? bytes.write(to: dataURL, options: .atomic)
    }

    private func decode(_ url: URL) -> TallyData? {
        guard let bytes = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(TallyData.self, from: bytes)
    }

    // MARK: photos

    func writePhoto(_ jpeg: Data, name: String) { try? jpeg.write(to: photosDir.appendingPathComponent(name), options: .atomic) }
    func readPhoto(_ name: String) -> NSImage? { NSImage(contentsOf: photosDir.appendingPathComponent(name)) }
    func deletePhoto(_ name: String) { try? FileManager.default.removeItem(at: photosDir.appendingPathComponent(name)) }
    func deleteAllPhotos() {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: photosDir, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: f) }
    }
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
