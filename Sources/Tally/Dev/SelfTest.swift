// DEV TOOL — `make selftest` checks persistence end to end in a temporary folder.
import AppKit

@MainActor
enum SelfTest {
    static func run() -> Bool {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tally-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var ok = true
        func check(_ cond: Bool, _ msg: String) { print(cond ? "  ✓ \(msg)" : "  ✗ \(msg)"); ok = ok && cond }

        // 1. Log on day 3 of a custom challenge, save, reload.
        let a = Store(storage: Storage(dir: dir))
        a.preset = .custom
        a.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
        let walk = a.customHabits[1]
        a.toggle(a.customHabits[0].id)
        a.adjust(walk.id, 3)
        a.setMood(4)
        let big = NSImage(size: NSSize(width: 4000, height: 3000), flipped: false) { r in NSColor.systemGreen.setFill(); r.fill(); return true }
        a.select(2)
        a.setPhoto(a.customHabits[0].id, big)
        a.save()

        let b = Store(storage: Storage(dir: dir))
        check(b.preset == .custom, "program survives a restart")
        check(b.today == 3, "challenge day survives a restart (day \(b.today))")
        check(b.entries(3).first { $0.id == walk.id }?.progress == 3, "counter progress survives (3 km)")
        check(b.mood(3) == 4, "mood survives")
        check(b.entries(2).first?.photo != nil, "photo survives")

        // 2. Photos are compressed.
        let photos = (try? FileManager.default.contentsOfDirectory(at: Storage(dir: dir).photosDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        if let f = photos.first, let img = NSImage(contentsOf: f), let rep = img.representations.first {
            let kb = ((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1024
            check(max(rep.pixelsWide, rep.pixelsHigh) <= 2048, "photo downscaled to \(rep.pixelsWide)×\(rep.pixelsHigh) (\(kb) KB)")
        } else { check(false, "photo file written") }

        // 3. Deleting a habit keeps past days as they were.
        b.select(3)
        for h in b.habits(on: 3) where !b.entries(3).first(where: { $0.id == h.id })!.isDone {
            h.kind == .photo ? b.setPhoto(h.id, big) : b.adjust(h.id, 1000)
        }
        b.select(2)
        for h in b.habits(on: 2) { if h.kind != .photo { b.adjust(h.id, 1000) } }
        check(b.isComplete(2), "day 2 complete before the edit")
        b.removeHabit(walk.id)
        check(b.habits(on: 2).contains { $0.id == walk.id }, "deleted habit still listed on past day 2")
        check(b.isComplete(2), "day 2 still complete after deleting a habit")
        check(!b.habits.contains { $0.id == walk.id }, "deleted habit gone from today on")

        // 4. Start over needs confirmation, then clears everything.
        b.requestProgram(.hard75)
        check(b.preset == .custom && b.pendingConfirm == .switchProgram(.hard75), "switching program waits for confirmation")
        b.cancelConfirm()
        check(b.preset == .custom && !b.logs.isEmpty, "cancel keeps the challenge")
        b.requestProgram(.hard75); b.confirm()
        b.save()
        let c = Store(storage: Storage(dir: dir))
        check(c.preset == .hard75 && c.logs.isEmpty && c.today == 1, "confirm starts a new 75 Hard challenge on day 1")
        check(((try? FileManager.default.contentsOfDirectory(atPath: Storage(dir: dir).photosDir.path)) ?? []).isEmpty, "old photos deleted")
        check(FileManager.default.fileExists(atPath: Storage(dir: dir).backupURL.path), "backup file kept")

        print(ok ? "selftest passed" : "selftest FAILED")
        return ok
    }
}
