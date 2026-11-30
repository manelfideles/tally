import AppKit

/// Where a Store keeps its data. The seam between app state and storage.
/// Every call is synchronous and silent: a failed write is ignored, exactly as before.
protocol Persistence {
    /// True when `save` outlives the process. Only a durable adapter is autosaved.
    var isDurable: Bool { get }
    /// The saved state, or nil when there is none (first run, or both files unreadable).
    func load() -> TallyData?
    func save(_ data: TallyData)
    func writePhoto(_ jpeg: Data, name: String)
    func readPhoto(_ name: String) -> NSImage?
    func deletePhoto(_ name: String)
    func deleteAllPhotos()
}

/// Keeps everything in RAM. For snapshots, previews and tests. It never touches the disk.
/// A class, so a Store and a test can share one instance (that is how a test restarts the app).
/// It keeps the `TallyData` value and does not encode JSON: the disk adapter owns the format.
final class MemoryPersistence: Persistence {
    private var data: TallyData?
    private var photos: [String: Data] = [:]

    var isDurable: Bool { false }
    func load() -> TallyData? { data }
    func save(_ data: TallyData) { self.data = data }
    func writePhoto(_ jpeg: Data, name: String) { photos[name] = jpeg }
    func readPhoto(_ name: String) -> NSImage? { photos[name].flatMap { NSImage(data: $0) } }
    func deletePhoto(_ name: String) { photos[name] = nil }
    func deleteAllPhotos() { photos = [:] }
}
