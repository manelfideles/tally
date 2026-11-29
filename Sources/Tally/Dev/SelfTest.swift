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
        ("reminders", ReminderSelfTest.run),
        ("store", StoreSelfTest.run),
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
