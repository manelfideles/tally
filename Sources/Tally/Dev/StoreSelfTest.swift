// DEV TOOL — selftest checks for the store: persistence, photo compression, deleting habits, start over.
import AppKit
import CryptoKit

@MainActor
enum StoreSelfTest {
    static func run(_ check: (Bool, String) -> Void) {
        let dir = SelfTest.scratchDir("store")
        let big = SelfTest.bigImage()

        // 1. Log on day 3 of a custom challenge, save, reload.
        let a = Store(persistence: DiskPersistence(dir: dir))
        a.preset = .custom
        a.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
        let walk = a.customHabits[1]
        a.toggle(a.customHabits[0].id)
        a.adjust(walk.id, 3)
        a.setMood(4)
        a.select(2)
        a.setPhoto(a.customHabits[0].id, big)
        a.save()

        let b = Store(persistence: DiskPersistence(dir: dir))
        check(b.preset == .custom, "program survives a restart")
        check(b.today == 3, "challenge day survives a restart (day \(b.today))")
        check(b.entries(3).first { $0.id == walk.id }?.progress == 3, "counter progress survives (3 km)")
        check(b.mood(3) == 4, "mood survives")
        check(b.entries(2).first?.photo != nil, "photo survives")

        // 2. Photos are compressed.
        let photos = (try? FileManager.default.contentsOfDirectory(at: DiskPersistence(dir: dir).photosDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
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
        let c = Store(persistence: DiskPersistence(dir: dir))
        check(c.preset == .hard75 && c.logs.isEmpty && c.today == 1, "confirm starts a new 75 Hard challenge on day 1")
        check(((try? FileManager.default.contentsOfDirectory(atPath: DiskPersistence(dir: dir).photosDir.path)) ?? []).isEmpty, "old photos deleted")
        check(FileManager.default.fileExists(atPath: DiskPersistence(dir: dir).backupURL.path), "backup file kept")

        // 5. The on-disk format is pinned. These hashes were measured on the code before the Persistence seam.
        // Do not edit them to make a run pass: a change here is a format change.
        do {
            let d = SelfTest.scratchDir("store-format")
            let f = Store(persistence: DiskPersistence(dir: d))
            fixedFormatState(f)
            f.save()
            let first = (try? Data(contentsOf: DiskPersistence(dir: d).dataURL)) ?? Data()
            f.cameraTimer = .s5
            f.logs["2020-01-02"]?.mood = 2
            f.save()
            let data = (try? Data(contentsOf: DiskPersistence(dir: d).dataURL)) ?? Data()
            let backup = (try? Data(contentsOf: DiskPersistence(dir: d).backupURL)) ?? Data()
            check(sha256(data) == "7c96dbd5f4589ef4b35de19045a384b277f15b12709386f431193a2a70f535e9", "data.json bytes match the golden hash")
            check(sha256(backup) == "83223e3d8c7bf1d609439a109bc7c5dc2b45c9e9f3408e611e652f6310b33673", "data.backup.json bytes match the golden hash")
            check(sha256(first) == sha256(backup), "the backup is the previous save, byte for byte")

            let l = Store(persistence: DiskPersistence(dir: d))
            check(l.preset == .custom && l.startDate == Date(timeIntervalSince1970: 1_577_836_800), "saved file loads: program and start date")
            check(l.customHabits.count == 3 && l.reminders.count == 2 && l.logs.count == 2, "saved file loads: habits, reminders, logs")
            check(l.cameraTimer == .s5 && l.logs["2020-01-02"]?.mood == 2, "saved file loads: camera timer and mood")
        }

        // 6. Photo rules that must not change: names, missing files, failed compression.
        do {
            let photoID = Habit.hard75[5].id
            let g = Store(persistence: DiskPersistence(dir: SelfTest.scratchDir("store-ghost")))
            g.logs[g.key(g.today)] = DayLog(habits: Habit.hard75, photos: [photoID.uuidString: "ghost.jpg"])
            check(g.entries.first { $0.id == photoID }?.photo == nil, "a missing photo file shows no photo")
            DiskPersistence(dir: SelfTest.scratchDir("store-ghost")).writePhoto(compressedJPEG(big)!.data, name: "ghost.jpg")
            check(g.entries.first { $0.id == photoID }?.photo != nil, "a missing photo is not cached: it shows once the file appears")

            let n = Store(persistence: DiskPersistence(dir: SelfTest.scratchDir("store-name")))
            n.setPhoto(photoID, big)
            check(n.logs[n.key(n.selectedDay)]?.photos[photoID.uuidString] == "\(n.key(n.selectedDay))_75000000.jpg", "photo file name is <day>_<habit id, 8 chars>.jpg")

            let bad = SelfTest.scratchDir("store-badphoto")
            let h = Store(persistence: DiskPersistence(dir: bad))
            h.setPhoto(photoID, NSImage())
            let named = h.logs[h.key(h.selectedDay)]?.photos[photoID.uuidString]
            check(h.entries.first { $0.id == photoID }?.photo != nil && named != nil, "failed compression: the photo shows and the log names a file")
            check(named.map { !FileManager.default.fileExists(atPath: DiskPersistence(dir: bad).photosDir.appendingPathComponent($0).path) } ?? false, "failed compression: no file is written")
        }

        // 7. Autosave runs for a disk Store and never for a memory Store.
        // The disk Store is the positive control: it proves the debounce fires inside the selftest.
        do {
            let d = SelfTest.scratchDir("store-autosave")
            let s = DiskPersistence(dir: d)
            let disk = Store(persistence: s)
            let m = MemoryPersistence()
            let mem = Store(persistence: m)
            disk.setMood(3)
            mem.setMood(3)
            var waited = 0.0
            while !FileManager.default.fileExists(atPath: s.dataURL.path) && waited < 3 {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
                waited += 0.1
            }
            check(FileManager.default.fileExists(atPath: s.dataURL.path), "a changed disk store autosaves")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            check(m.load() == nil, "a changed memory store never autosaves")
            withExtendedLifetime((disk, mem)) {}
        }

        // 8. A memory Store round trip, and the first-run defaults.
        do {
            let encode: (TallyData?) -> Data? = { d in
                let enc = JSONEncoder()
                enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                enc.dateEncodingStrategy = .iso8601
                return d.flatMap { try? enc.encode($0) }
            }
            let m = MemoryPersistence()
            let a = Store(persistence: m)
            fixedFormatState(a)
            a.save()
            let x = encode(m.load())
            let b = Store(persistence: m)
            b.save()
            let y = encode(m.load())
            check(x != nil && x == y, "save, load, save gives the same data (every saved field is mapped)")
            check(b.preset == .custom && b.cameraTimer == .s10 && b.reminders.count == 2 && b.logs.count == 2, "a memory store restores what was saved")
            let fresh = Store(persistence: MemoryPersistence())
            check(fresh.preset == .hard75 && fresh.logs.isEmpty && fresh.today == 1 && fresh.cameraTimer == .s3, "a new memory store starts with the first-run defaults")
        }

        // 9. Photos through a memory adapter: write, read, clear, start over, failed compression.
        do {
            let photoID = Habit.hard75[5].id
            func photoName(_ s: Store) -> String? { s.logs[s.key(s.selectedDay)]?.photos[photoID.uuidString] }
            func shown(_ s: Store) -> Bool { s.entries.first { $0.id == photoID }?.photo != nil }

            let m = MemoryPersistence()
            let s = Store(persistence: m)
            s.setPhoto(photoID, big)
            let name = photoName(s) ?? ""
            check(m.readPhoto(name) != nil && shown(s), "photo bytes reach the adapter and the entry shows the photo")
            s.save()
            check(shown(Store(persistence: m)), "a store with a cold cache reads the photo from the adapter")
            s.clearPhoto(photoID)
            check(m.readPhoto(name) == nil && !shown(s), "clearing a photo deletes it from the adapter and the entry")

            let m2 = MemoryPersistence()
            let t = Store(persistence: m2)
            t.setPhoto(photoID, big)
            let name2 = photoName(t) ?? ""
            t.requestStartOver(); t.confirm()
            check(m2.readPhoto(name2) == nil && t.logs.isEmpty, "start over deletes the photos from the adapter")

            let m3 = MemoryPersistence()
            let u = Store(persistence: m3)
            u.setPhoto(photoID, NSImage())
            check(shown(u) && photoName(u) != nil && m3.readPhoto(photoName(u) ?? "") == nil, "failed compression with a memory adapter: shown, named, not written")
        }

        // 10. PhotoLibrary at its own interface.
        do {
            let id = Habit.hard75[5].id
            let m = MemoryPersistence()
            let lib = PhotoLibrary(m)
            check(PhotoLibrary.fileName(dayKey: "2026-11-29", habit: id) == "2026-11-29_75000000.jpg", "photo file name scheme")
            let name = lib.add(big, dayKey: "2026-11-29", habit: id)
            check(name == "2026-11-29_75000000.jpg" && m.readPhoto(name) != nil, "add returns the file name and writes the bytes")
            check(lib.image(named: name) != nil && lib.image(named: "nope.jpg") == nil, "image(named:) finds a stored photo and not a missing one")
            lib.remove(name)
            check(lib.image(named: name) == nil && m.readPhoto(name) == nil, "remove deletes from the cache and the adapter")
            let n1 = lib.add(big, dayKey: "2026-11-29", habit: id), n2 = lib.add(big, dayKey: "2026-11-30", habit: id)
            lib.removeAll()
            check(lib.image(named: n1) == nil && lib.image(named: n2) == nil && m.readPhoto(n1) == nil && m.readPhoto(n2) == nil, "removeAll clears the cache and the adapter")
            lib.preload(big, named: "sample-1.jpg")
            check(lib.image(named: "sample-1.jpg") != nil && m.readPhoto("sample-1.jpg") == nil, "preload fills the cache and writes nothing")
        }

        // 11. Viewing a saved photo (S1: open and close).
        do {
            let photoID = Habit.hard75[5].id
            let s = Store(persistence: MemoryPersistence())
            s.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
            s.viewPhoto(photoID)
            check(s.viewedPhoto == nil, "view photo: a habit with no photo does not open")
            s.select(2); s.setPhoto(photoID, big)
            s.viewPhoto(Habit.hard75[0].id)
            check(s.viewedPhoto == nil, "view photo: a habit that is not a photo habit does not open")
            s.viewPhoto(photoID)
            check(s.viewedPhoto == PhotoRef(day: 2, habit: photoID), "view photo: a past day's photo opens with that day")
            check(s.entries(2).first { $0.id == photoID }?.photo != nil, "view photo: the past day's entry has the photo")
            s.closePhoto()
            check(s.viewedPhoto == nil && s.selectedDay == 2, "close photo: the view closes and the day stays")
            s.select(s.today); s.setPhoto(photoID, big); s.viewPhoto(photoID)
            check(s.viewedPhoto == PhotoRef(day: 3, habit: photoID), "view photo: today's photo opens with today")
        }

        // 12. Viewing a photo is guarded (S2).
        do {
            let photoID = Habit.hard75[5].id
            func fresh() -> Store {
                let s = Store(persistence: MemoryPersistence())
                s.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
                s.select(2); s.setPhoto(photoID, big)
                return s
            }
            let a = fresh()
            a.openCamera(photoID); a.viewPhoto(photoID)
            check(a.viewedPhoto == nil, "view photo: does not open while the camera is open")
            let b = fresh()
            b.viewPhoto(photoID); b.select(1); b.select(3)
            check(b.selectedDay == 2 && b.viewedPhoto != nil, "view photo: the day cannot change while it is open")
            b.openCamera(photoID)
            check(b.cameraHabit == nil, "view photo: the camera does not open while it is open")
            b.closePhoto(); b.select(1)
            check(b.selectedDay == 1, "close photo: the day can change again")
            let c = fresh()
            c.viewPhoto(photoID); c.clearPhoto(photoID)
            check(c.viewedPhoto == nil, "view photo: clearing the viewed photo closes the view")
            let d = fresh()
            d.viewPhoto(photoID); d.requestStartOver(); d.confirm()
            check(d.viewedPhoto == nil && d.selectedDay == 1, "view photo: starting over closes the view")
            let e = Store(persistence: MemoryPersistence())
            e.preset = .custom
            let custom = Habit(title: "Selfie", kind: .photo)
            e.customHabits = [custom]
            e.setPhoto(custom.id, big); e.viewPhoto(custom.id)
            check(e.viewedPhoto != nil, "view photo: opens for a custom photo habit")
            e.removeHabit(custom.id)
            check(e.viewedPhoto == nil, "view photo: removing the habit closes the view")
        }

        // 13. Stepping between photos (S3).
        do {
            let photoID = Habit.hard75[5].id
            let s = Store(persistence: MemoryPersistence())
            s.startDate = Calendar.current.date(byAdding: .day, value: -3, to: Calendar.current.startOfDay(for: .now))!   // today is day 4
            for d in [1, 3, 4] { s.select(d); s.setPhoto(photoID, big) }   // day 2 has no photo
            check(s.photoTimeline.map(\.day) == [1, 3, 4], "photo timeline: the days that have a photo, oldest first")
            s.stepPhoto(-1)
            check(s.viewedPhoto == nil, "step photo: does nothing when no view is open")
            s.viewPhoto(photoID)
            s.stepPhoto(1)
            check(s.viewedPhoto?.day == 4 && s.selectedDay == 4, "step photo: next at the last photo stays on it")
            s.stepPhoto(-1)
            check(s.viewedPhoto?.day == 3 && s.selectedDay == 3, "step photo: previous goes to the earlier photo and the day follows")
            s.stepPhoto(-1)
            check(s.viewedPhoto?.day == 1 && s.selectedDay == 1, "step photo: it skips a day with no photo")
            s.stepPhoto(-1)
            check(s.viewedPhoto?.day == 1 && s.selectedDay == 1, "step photo: previous at the first photo stays on it (no wrap)")
            s.stepPhoto(1); s.stepPhoto(1)
            check(s.viewedPhoto?.day == 4 && s.selectedDay == 4, "step photo: next moves forward again")
            s.closePhoto()
            check(s.viewedPhoto == nil && s.selectedDay == 4, "close photo: closing keeps the day it ended on")
            s.select(3)
            check(s.selectedDay == 3, "close photo: the day keys work again")
        }
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Fixed state for the on-disk format check. All ids and dates are fixed, so the bytes never change.
    private static func fixedFormatState(_ f: Store) {
        let h1 = Habit(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!, title: "Meditate", detail: "10 min")
        let h2 = Habit(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!, title: "Walk", kind: .counter, goal: 8, step: 0.5, unit: "km")
        let h3 = Habit(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!, title: "Progress photo", kind: .photo)
        f.preset = .custom
        f.startDate = Date(timeIntervalSince1970: 1_577_836_800)          // 2020-01-01T00:00:00Z
        f.customHabits = [h1, h2, h3]
        f.reminders = [Reminder(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!, minutes: 420, label: "Morning"),
                       Reminder(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!, minutes: 1260, label: "Close the day", isOn: false)]
        f.cameraTimer = .s10
        var d1 = DayLog(habits: [h1, h2, h3], mood: 4)
        d1.progress[h1.id.uuidString] = 1
        d1.progress[h2.id.uuidString] = 3.5
        d1.photos[h3.id.uuidString] = "2020-01-01_000000A3.jpg"
        f.logs = ["2020-01-01": d1, "2020-01-02": DayLog(habits: [h1, h2, h3], progress: [h1.id.uuidString: 1])]
    }
}
