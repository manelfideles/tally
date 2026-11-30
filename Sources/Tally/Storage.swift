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
