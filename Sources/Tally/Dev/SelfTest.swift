// DEV TOOL — `make selftest` runs the self-test suites. `--selftest <area>` runs one suite.
import AppKit

@MainActor
enum SelfTest {
    typealias Check = (Bool, String) -> Void

    /// One line per suite, ALPHABETICAL by name. Each line ends with a comma.
    /// A new suite adds one line and nothing else.
    static let suites: [(name: String, run: (Check) -> Void)] = [
        ("camera", CameraSelfTest.run),
        ("challenge", ChallengeSelfTest.run),
        ("login", LoginSelfTest.run),
        ("mood", MoodSelfTest.run),
        ("reminders", ReminderSelfTest.run),
        ("store", StoreSelfTest.run),
    ]
    static var areas: [String] { suites.map(\.name) }

    /// One temp root per process. The driver removes it when the run ends.
    private static let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("tally-selftest-\(UUID().uuidString)")

    /// A folder of its own for one suite (not created here; `DiskPersistence(dir:)` creates it).
    static func scratchDir(_ suite: String) -> URL { root.appendingPathComponent(suite) }

    /// The 4000×3000 green photo. A new image per call, so suites share no state.
    static func bigImage() -> NSImage {
        NSImage(size: NSSize(width: 4000, height: 3000), flipped: false) { r in NSColor.systemGreen.setFill(); r.fill(); return true }
    }

    /// `area == nil` runs every suite in registry order.
    static func run(area: String? = nil) -> Bool {
        _ = NSApplication.shared
        defer { try? FileManager.default.removeItem(at: root) }
        var ok = true
        func check(_ cond: Bool, _ msg: String) { print(cond ? "  ✓ \(msg)" : "  ✗ \(msg)"); ok = ok && cond }
        for s in suites where area == nil || area == s.name {
            print("[\(s.name)]")
            s.run(check)
        }
        print(ok ? "selftest passed" : "selftest FAILED")
        return ok
    }
}
