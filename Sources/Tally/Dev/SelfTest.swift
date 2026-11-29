// DEV TOOL — `make selftest` runs the self-test suites. `--selftest <area>` runs one suite.
import AppKit
import AVFoundation
import SwiftUI

@MainActor
enum SelfTest {
    typealias Check = (Bool, String) -> Void

    /// One line per suite, ALPHABETICAL by name. Each line ends with a comma.
    /// A new suite adds one line and nothing else.
    static let suites: [(name: String, run: (Check) -> Void)] = [
        ("legacy", legacyRun),
        ("login", LoginSelfTest.run),
    ]
    static var areas: [String] { suites.map(\.name) }

    /// One temp root per process. The driver removes it when the run ends.
    private static let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("tally-selftest-\(UUID().uuidString)")

    /// A folder of its own for one suite (not created here; `Storage(dir:)` creates it).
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

    private static func legacyRun(_ check: Check) {
        let dir = SelfTest.scratchDir("legacy")
        let big = SelfTest.bigImage()

        // 1. Log on day 3 of a custom challenge, save, reload.
        let a = Store(storage: Storage(dir: dir))
        a.preset = .custom
        a.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
        let walk = a.customHabits[1]
        a.toggle(a.customHabits[0].id)
        a.adjust(walk.id, 3)
        a.setMood(4)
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

        // 5. Reminder notifications (pure planner; the notification center is never touched here).
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
            utc.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))!
        }
        func rem(_ h: Int, _ m: Int = 0, _ label: String, on: Bool = true) -> Reminder {
            var r = Reminder(minutes: h * 60 + m, label: label); r.isOn = on; return r
        }
        func dayOf(_ n: PlannedNotification) -> String { String(format: "%04d-%02d-%02d", n.components.year!, n.components.month!, n.components.day!) }
        let now0 = at(2026, 11, 29, 10)
        let far = utc.date(byAdding: .day, value: 75, to: now0)!
        let r1 = rem(7, 0, "Morning"), r2 = rem(13, 0, "Water check"), r3 = rem(18, 0, "Muted", on: false)
        func plan(_ rs: [Reminder], now: Date = now0, habits: Int = 6, left: [String] = ["Water", "Read"],
                  complete: Bool = false, last: Date = far) -> [PlannedNotification] {
            ReminderPlanner.plan(reminders: rs, now: now, calendar: utc, habitCount: habits,
                                 leftToday: left, todayComplete: complete, lastDate: last)
        }
        let p = plan([r1, r2, r3])
        check(p.count == 13, "reminder plan: 1 today + 6 future days for 2 active reminders")
        let future = p.filter { dayOf($0) != "2026-11-29" }
        check(future.count == 12 && future.allSatisfy { ($0.components.hour!, $0.components.minute!) == (7, 0) || ($0.components.hour!, $0.components.minute!) == (13, 0) }
              && Set(future.map(dayOf)).count == 6, "reminder plan: every future day has each reminder at its HH:MM")
        check(!p.contains { $0.title == "Muted" }, "reminder plan: muted reminder never scheduled")
        check(!p.contains { dayOf($0) == "2026-11-29" && $0.components.hour == 7 }, "reminder plan: past time today is skipped")
        check(plan([rem(10, 0, "Now")]).allSatisfy { dayOf($0) != "2026-11-29" }, "reminder plan: a time equal to now is skipped")
        let done = plan([r1, r2, r3], complete: true)
        check(!done.contains { dayOf($0) == "2026-11-29" } && done.count == 12, "reminder plan: nothing today when today is complete")
        check(p.first { $0.title == "Water check" && dayOf($0) == "2026-11-29" }?.body == "Left today: Water, Read", "reminder plan: today body lists what is left")
        check(ReminderPlanner.todayBody(left: ["A", "B", "C"]) == "Left today: A, B, C"
              && ReminderPlanner.todayBody(left: ["A", "B", "C", "D"]) == "Left today: A, B, C, +1 more"
              && ReminderPlanner.todayBody(left: ["A", "B", "C", "D", "E"]) == "Left today: A, B, C, +2 more", "reminder plan: body shows at most 3 titles")
        check(p.first { dayOf($0) == "2026-11-30" }?.body == "6 habits to log today."
              && plan([r1], habits: 1).first { dayOf($0) == "2026-11-30" }?.body == "1 habit to log today.", "reminder plan: future body counts habits")
        check(p.first { $0.title == "Water check" } != nil && plan([rem(13, 0, "  ")]).first?.title == "Tally", "reminder plan: title is the label, blank label falls back")
        check(p.allSatisfy { $0.id.hasPrefix(ReminderPlanner.idPrefix) } && Set(p.map(\.id)).count == p.count, "reminder plan: ids are unique and prefixed")
        let many = (8...17).map { rem($0, 0, "R\($0)") }
        let capped = plan(many, now: at(2026, 11, 29, 7))
        check(capped.count == 60 && capped.map(\.fireDate) == capped.map(\.fireDate).sorted() && dayOf(capped[0]) == "2026-11-29", "reminder plan: capped at 60, earliest kept")
        check(plan([r1, r2], last: utc.date(byAdding: .day, value: 1, to: now0)!).count == 3, "reminder plan: stops after the challenge end date")
        check(plan([r1, r2], habits: 0).isEmpty && plan([]).isEmpty, "reminder plan: no habits or no reminders gives no alerts")
        let late = plan([rem(23, 55, "Late"), rem(0, 0, "Early")], now: at(2026, 11, 29, 23, 50))
        check(late.filter { dayOf($0) == "2026-11-29" }.count == 1 && late.filter { dayOf($0) == "2026-11-30" }.count == 2, "reminder plan: crosses midnight")

        // Store-level plan (live calendar; `now` is 00:01 today so 12:00 and 15:00 are always ahead).
        let s = Store(storage: nil)
        s.preset = .custom
        let cal = Calendar.current
        let soon = cal.startOfDay(for: .now).addingTimeInterval(60)
        let ra = rem(12, 0, "Noon"), rb = rem(15, 0, "Three")
        s.reminders = [ra, rb]
        func count(_ id: UUID, _ ps: [PlannedNotification]) -> Int { ps.filter { $0.id.hasSuffix(id.uuidString) }.count }
        let before = s.reminderPlan(now: soon)
        s.reminders[0].isOn = false
        let muted = s.reminderPlan(now: soon)
        check(count(ra.id, before) == 7 && count(rb.id, before) == 7 && count(ra.id, muted) == 0 && count(rb.id, muted) == 7, "store plan: muting a reminder drops its alerts")
        s.reminders[0].isOn = true
        s.removeReminder(ra.id)
        let deleted = s.reminderPlan(now: soon)
        check(count(ra.id, deleted) == 0 && count(rb.id, deleted) == 7, "store plan: deleting a reminder drops its alerts")
        s.shiftReminder(rb.id, minutes: 15)
        let moved = s.reminderPlan(now: soon)
        check(moved.count == 7 && moved.allSatisfy { $0.components.hour == 15 && $0.components.minute == 15 }, "store plan: editing a reminder time moves its alerts")
        s.select(s.today)
        let first = s.habits[0]
        let todayKey = cal.dateComponents([.year, .month, .day], from: .now)
        func isToday(_ n: PlannedNotification) -> Bool { n.components.year == todayKey.year && n.components.month == todayKey.month && n.components.day == todayKey.day }
        let b1 = s.reminderPlan(now: soon).first(where: isToday)?.body ?? ""
        s.toggle(first.id)
        let b2 = s.reminderPlan(now: soon).first(where: isToday)?.body ?? ""
        check(b1.contains(first.title) && !b2.contains(first.title) && b2.hasPrefix("Left today:"), "store plan: logging a habit updates today's text")
        for h in s.habits where !s.entries(s.today).first(where: { $0.id == h.id })!.isDone {
            h.kind == .photo ? s.setPhoto(h.id, big) : s.adjust(h.id, 1000)
        }
        let full = s.reminderPlan(now: soon)
        check(s.isComplete(s.today) && !full.contains(where: isToday) && full.count == 6, "store plan: a complete day schedules nothing today")
        check(AlertStatus.initial(bundleIdentifier: nil) == .unbundled && AlertStatus.initial(bundleIdentifier: "x") == .unknown, "alert status: unbundled run is detected")
        check(AlertStatus.from(.authorized) == .authorized && AlertStatus.from(.denied) == .denied
              && AlertStatus.from(.notDetermined) == .notDetermined && AlertStatus.from(.provisional) == .authorized, "alert status: system status maps")

        let u = Store(storage: nil)
        u.startReminders()
        check(!ReminderAlerts.isBundled && u.alertStatus == .unbundled, "reminder pipeline: startReminders is a no-op unbundled")

        // Setup must never scroll: measure its rendered height in each alert state, light and dark.
        func setupHeight(_ status: AlertStatus, _ scheme: ColorScheme) -> Int {
            let st = Store(storage: nil)
            st.preset = .custom
            st.alertStatus = status
            let r = ImageRenderer(content: SetupView(theme: .graphite(scheme)).environmentObject(st)
                .environment(\.staticRender, true).environment(\.colorScheme, scheme))
            r.scale = 1
            return r.cgImage?.height ?? 0
        }
        var hs: [AlertStatus: [Int]] = [:]
        for st in [AlertStatus.authorized, .denied, .unbundled, .notDetermined, .unknown] { hs[st] = [setupHeight(st, .light), setupHeight(st, .dark)] }
        let worst = hs.values.flatMap { $0 }.max() ?? 0
        let summary = "(authorized \(hs[.authorized]!), denied \(hs[.denied]!), unbundled \(hs[.unbundled]!))"
        check(worst > 0 && worst <= 720, "setup layout: alert hints fit in <= 720 pt \(summary)")
        check(hs[.denied]!.indices.allSatisfy { hs[.denied]![$0] - hs[.authorized]![$0] <= 56 }
              && hs[.unbundled]!.indices.allSatisfy { hs[.unbundled]![$0] - hs[.authorized]![$0] <= 56 }, "setup layout: hint adds at most 56 pt")
        check(hs[.authorized] == hs[.notDetermined] && hs[.authorized] == hs[.unknown], "setup layout: no hint when authorized or undetermined")

        // 6. Camera store flow (no hardware).
        let cs = Store(storage: Storage(dir: dir.appendingPathComponent("cam")))
        cs.preset = .hard75
        cs.startDate = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))!
        let photoID = Habit.hard75[5].id
        func photoEntry() -> HabitEntry? { cs.entries.first { $0.id == photoID } }
        cs.openCamera(photoID)
        check(cs.cameraHabit == photoID, "camera opens on a photo habit")
        cs.cancelCamera(); cs.openCamera(Habit.hard75[0].id)
        check(cs.cameraHabit == nil, "camera ignores a non-photo habit")
        cs.openCamera(UUID())
        check(cs.cameraHabit == nil, "camera ignores an unknown habit id")
        cs.openCamera(photoID); cs.cancelCamera()
        check(cs.cameraHabit == nil && photoEntry()?.photo == nil, "cancel closes the camera and saves no photo")
        let dayBefore = cs.selectedDay
        cs.openCamera(photoID); cs.select(dayBefore - 1)
        let held = cs.selectedDay == dayBefore
        cs.cancelCamera(); cs.select(dayBefore - 1)
        check(held && cs.selectedDay == dayBefore - 1, "day cannot change while the camera is open")
        cs.select(dayBefore)
        cs.openCamera(photoID); cs.useCameraPhoto(big)
        let camPhotos = (try? FileManager.default.contentsOfDirectory(atPath: Storage(dir: dir.appendingPathComponent("cam")).photosDir.path)) ?? []
        check(cs.cameraHabit == nil && photoEntry()?.photo != nil && photoEntry()?.isDone == true && !camPhotos.isEmpty,
              "use photo saves, marks the habit done, closes the camera")
        cs.clearPhoto(photoID)
        cs.useCameraPhoto(big)
        check(photoEntry()?.photo == nil, "use photo without an open camera does nothing")

        // 6. Mirrored crop (pure, no hardware).
        func quadrants(_ w: Int, _ h: Int) -> CGImage? {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ x: Int, _ y: Int) {   // y from the top
                ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
                ctx.fill(CGRect(x: x, y: h - y - h / 2, width: w / 2, height: h / 2))
            }
            fill(1, 0, 0, 0, 0); fill(0, 0, 1, w / 2, 0); fill(0, 1, 0, 0, h / 2); fill(1, 1, 1, w / 2, h / 2)
            return ctx.makeImage()
        }
        func pixel(_ cg: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))   // y from the top
            return (Int(px[0]), Int(px[1]), Int(px[2]))
        }
        func is_(_ p: (r: Int, g: Int, b: Int), _ r: Int, _ g: Int, _ b: Int) -> Bool {
            abs(p.r - r) <= 8 && abs(p.g - g) <= 8 && abs(p.b - b) <= 8
        }
        func corners(_ c: CGImage) -> [(r: Int, g: Int, b: Int)] {
            [pixel(c, 0, 0), pixel(c, c.width - 1, 0), pixel(c, 0, c.height - 1), pixel(c, c.width - 1, c.height - 1)]
        }
        let q = quadrants(8, 6)!
        let qc = corners(q)
        check(is_(qc[0], 255, 0, 0) && is_(qc[1], 0, 0, 255) && is_(qc[2], 0, 255, 0) && is_(qc[3], 255, 255, 255),
              "test helper reads the source quadrants")
        let m = mirroredCrop(q, aspect: 4.0 / 3.0)!
        let mc = corners(m)
        check(m.width == 8 && m.height == 6 && is_(mc[0], 0, 0, 255) && is_(mc[1], 255, 0, 0) && is_(mc[2], 255, 255, 255) && is_(mc[3], 0, 255, 0),
              "mirroredCrop flips left to right")
        check(is_(mc[0], 0, 0, 255) && is_(mc[2], 255, 255, 255) && !is_(mc[2], 0, 255, 0), "mirroredCrop does not flip top to bottom")
        let wide = mirroredCrop(quadrants(16, 9)!, aspect: 4.0 / 3.0)!
        check(wide.width == 12 && wide.height == 9, "mirroredCrop centre-crops 16:9 to 4:3 (\(wide.width)×\(wide.height))")
        let narrow = mirroredCrop(quadrants(6, 8)!, aspect: 4.0 / 3.0)!
        check(narrow.width == 6 && narrow.height == 4, "mirroredCrop narrow image keeps full width (\(narrow.width)×\(narrow.height))")

        // 7. Camera gate (pure).
        check([AVAuthorizationStatus.authorized, .notDetermined, .denied].allSatisfy { CameraGate.gate(bundled: false, status: $0, hasDevice: true) == .unbundled },
              "unbundled run never touches the camera")
        check(CameraGate.gate(bundled: true, status: .denied, hasDevice: true) == .denied
              && CameraGate.gate(bundled: true, status: .restricted, hasDevice: true) == .denied,
              "denied and restricted show the settings message")
        check(CameraGate.gate(bundled: true, status: .authorized, hasDevice: false) == .noDevice, "no camera device is reported")
        check(CameraGate.gate(bundled: true, status: .notDetermined, hasDevice: true) == .ask
              && CameraGate.gate(bundled: true, status: .authorized, hasDevice: true) == .go, "first run asks, then goes")

        // 8. Camera timer: default, persistence, bad values, countdown (no hardware).
        let tdir = dir.appendingPathComponent("timer")
        let t1 = Store(storage: Storage(dir: tdir))
        check(t1.cameraTimer == .s3 && CameraTimer.default == .s3, "camera timer defaults to 3 s")
        check(CameraTimer.allCases.map(\.label) == ["Off", "3 s", "5 s", "10 s"], "camera timer offers Off, 3, 5 and 10 s")
        t1.cameraTimer = .s10
        t1.save()
        check(Store(storage: Storage(dir: tdir)).cameraTimer == .s10, "camera timer choice survives a restart")
        t1.cameraTimer = .off
        t1.save()
        check(Store(storage: Storage(dir: tdir)).cameraTimer == .off, "camera timer Off survives a restart")
        t1.cameraTimer = .s5
        t1.requestStartOver(); t1.confirm(); t1.save()
        check(Store(storage: Storage(dir: tdir)).cameraTimer == .s5, "start over keeps the camera timer")
        func rewrite(_ edit: (inout [String: Any]) -> Void) {
            let url = Storage(dir: tdir).dataURL
            var obj = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
            edit(&obj)
            try? JSONSerialization.data(withJSONObject: obj).write(to: url)
        }
        rewrite { $0.removeValue(forKey: "cameraTimer") }
        let old = Store(storage: Storage(dir: tdir))
        check(old.cameraTimer == .s3 && old.preset == .hard75, "old data.json without the key loads with a 3 s timer")
        rewrite { $0["cameraTimer"] = 7 }
        let bad = Store(storage: Storage(dir: tdir))
        check(bad.cameraTimer == .s3 && bad.preset == .hard75 && bad.today == 1, "unknown camera timer value falls back to 3 s and the file still loads")
        rewrite { $0["cameraTimer"] = "soon" }
        rewrite { $0["cameraTimer"] = 3.5 }
        check(Store(storage: Storage(dir: tdir)).cameraTimer == .s3, "a fractional camera timer value falls back to 3 s")
        rewrite { $0["cameraTimer"] = "soon" }
        let junk = Store(storage: Storage(dir: tdir))
        check(junk.cameraTimer == .s3 && junk.preset == .hard75 && junk.today == 1, "a non-number camera timer value falls back to 3 s and the file still loads")
        rewrite { $0["cameraTimer"] = NSNull() }
        check(Store(storage: Storage(dir: tdir)).cameraTimer == .s3, "a null camera timer value falls back to 3 s")
        var cd = Countdown(seconds: 3)
        let fires = [cd.tick(), cd.tick(), cd.tick(), cd.tick()]
        check(fires == [false, false, true, false] && cd.remaining == 0, "countdown fires once at 0, never early, never twice")
        var zero = Countdown(seconds: 0)
        check(!zero.tick() && zero.remaining == 0 && Countdown(seconds: -4).remaining == 0, "countdown of 0 or less never fires")
        let cam = CameraController()
        cam.take(after: 3)
        check(cam.countdown == nil, "take(after:) does nothing when the camera is not live")
        cam.start()   // unbundled: the gate stops before any capture API, so no hardware is touched
        check(cam.phase == .unbundled, "(setup) controller starts without touching the camera")
        cam.take(after: 3)
        check(cam.countdown == nil, "take(after:) does nothing in a phase that is not live")
        cam.phase = .live
        cam.take(after: 3)
        check(cam.countdown == 3, "take(after:) starts the countdown at the chosen seconds")
        cam.take(after: 10)
        check(cam.countdown == 3, "a second Take during a countdown does not restart it")
        cam.tickCountdown()
        check(cam.countdown == 2 && !cam.snapshotRequested, "countdown shows 2 and takes no photo early")
        cam.cancelCountdown()
        check(cam.countdown == nil && !cam.snapshotRequested, "Cancel timer stops the countdown and takes no photo")
        cam.cancelCountdown()
        check(cam.countdown == nil, "cancelling twice is safe")
        cam.take(after: 2)
        cam.tickCountdown(); cam.tickCountdown()
        check(cam.countdown == nil && cam.snapshotRequested, "the photo is taken when the countdown reaches 0")
        cam.tickCountdown()
        check(cam.countdown == nil, "a stray tick after the photo does nothing")
        cam.stop(); cam.start(); cam.phase = .live
        cam.take(after: 3)
        cam.stop()
        check(cam.countdown == nil && !cam.snapshotRequested, "stop (Cancel, Esc, popover close) cancels the countdown, no photo")
        cam.tickCountdown()
        check(cam.countdown == nil && !cam.snapshotRequested, "a late tick after stop takes no photo")
        cam.take()
        check(!cam.snapshotRequested, "take() after stop leaves no snapshot request behind")
        cam.start(); cam.phase = .live
        cam.take(after: 3)
        cam.phase = .captured
        cam.tickCountdown()
        check(cam.countdown == nil && !cam.snapshotRequested, "countdown ends if the camera leaves the live phase")
        cam.start(); cam.phase = .live
        cam.take(after: 0)
        check(cam.countdown == nil && cam.snapshotRequested, "timer Off takes the photo at once")
        cam.stop()

        // Camera card layout: same height with and without a countdown.
        func cardHeight(_ countdown: Int?, _ scheme: ColorScheme) -> Int {
            let r = ImageRenderer(content: CameraView(habitID: Habit.hard75[5].id, theme: .graphite(scheme), staticCountdown: countdown)
                .environmentObject(Store(storage: nil)).environment(\.staticRender, true).environment(\.colorScheme, scheme))
            r.scale = 1
            return r.cgImage?.height ?? 0
        }
        let heights = [ColorScheme.light, .dark].flatMap { sc in [nil, 3, 10].map { cardHeight($0, sc) } }
        check(heights.allSatisfy { $0 > 0 } && Set(heights).count == 1, "camera card keeps its height with the countdown on or off (\(heights.first ?? 0) pt)")
    }
}
