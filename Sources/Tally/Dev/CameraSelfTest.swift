// DEV TOOL — selftest checks for the camera: store flow, mirrored crop, gate, timer, countdown, card layout.
import AppKit
import AVFoundation
import SwiftUI

/// A camera that does nothing on its own. The test plays its events by hand, in the order it wants.
private final class FakeCaptureSource: CaptureSource {
    var onEvent: ((CaptureEvent) -> Void)?
    var previewSession: AVCaptureSession? { nil }
    var inputs = CameraGateInputs(bundled: true, status: .authorized, hasDevice: true)   // default: go
    var starts = 0, stops = 0, snapshotRequests = 0, gateReads = 0, accessRequests = 0
    var pendingAccess: ((Bool) -> Void)?
    func gateInputs() -> CameraGateInputs { gateReads += 1; return inputs }
    func requestAccess(_ completion: @escaping (Bool) -> Void) { accessRequests += 1; pendingAccess = completion }
    func start() { starts += 1 }
    func stop() { stops += 1 }
    func requestSnapshot() { snapshotRequests += 1 }
    func emit(_ e: CaptureEvent) { onEvent?(e) }            // the test plays the adapter's hop: main, synchronous
    func answerAccess(_ granted: Bool) { pendingAccess?(granted); pendingAccess = nil }
}

/// A clock the test beats by hand. It keeps the last `beat`, so a stray or late beat can be played after cancel.
private final class FakeClock {
    var beat: (() -> Void)?
    var starts = 0, cancels = 0
    func make(_ b: @escaping () -> Void) -> () -> Void { starts += 1; beat = b; return { [self] in cancels += 1 } }
}

// What the fake source reports for each gate outcome. The real `CameraGate.gate` still decides.
private let go = CameraGateInputs(bundled: true, status: .authorized, hasDevice: true)
private let ask = CameraGateInputs(bundled: true, status: .notDetermined, hasDevice: true)
private let denied = CameraGateInputs(bundled: true, status: .denied, hasDevice: true)
private let noDevice = CameraGateInputs(bundled: true, status: .authorized, hasDevice: false)
private func unbundled(_ status: AVAuthorizationStatus) -> CameraGateInputs { CameraGateInputs(bundled: false, status: status, hasDevice: false) }

@MainActor
enum CameraSelfTest {
    static func run(_ check: (Bool, String) -> Void) {
        let dir = SelfTest.scratchDir("camera")
        let big = SelfTest.bigImage()

        // 1. Camera store flow (no hardware).
        let cs = Store(persistence: DiskPersistence(dir: dir.appendingPathComponent("cam")))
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
        let camPhotos = (try? FileManager.default.contentsOfDirectory(atPath: DiskPersistence(dir: dir.appendingPathComponent("cam")).photosDir.path)) ?? []
        check(cs.cameraHabit == nil && photoEntry()?.photo != nil && photoEntry()?.isDone == true && !camPhotos.isEmpty,
              "use photo saves, marks the habit done, closes the camera")
        cs.clearPhoto(photoID)
        cs.useCameraPhoto(big)
        check(photoEntry()?.photo == nil, "use photo without an open camera does nothing")

        // 2. Mirrored crop (pure, no hardware).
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

        // 3. Camera gate (pure).
        check([AVAuthorizationStatus.authorized, .notDetermined, .denied].allSatisfy { CameraGate.gate(bundled: false, status: $0, hasDevice: true) == .unbundled },
              "unbundled run never touches the camera")
        check(CameraGate.gate(bundled: true, status: .denied, hasDevice: true) == .denied
              && CameraGate.gate(bundled: true, status: .restricted, hasDevice: true) == .denied,
              "denied and restricted show the settings message")
        check(CameraGate.gate(bundled: true, status: .authorized, hasDevice: false) == .noDevice, "no camera device is reported")
        check(CameraGate.gate(bundled: true, status: .notDetermined, hasDevice: true) == .ask
              && CameraGate.gate(bundled: true, status: .authorized, hasDevice: true) == .go, "first run asks, then goes")

        // 4. Camera timer: default, persistence, bad values, countdown (no hardware).
        let tdir = dir.appendingPathComponent("timer")
        let t1 = Store(persistence: DiskPersistence(dir: tdir))
        check(t1.cameraTimer == .s3 && CameraTimer.default == .s3, "camera timer defaults to 3 s")
        check(CameraTimer.allCases.map(\.label) == ["Off", "3 s", "5 s", "10 s"], "camera timer offers Off, 3, 5 and 10 s")
        t1.cameraTimer = .s10
        t1.save()
        check(Store(persistence: DiskPersistence(dir: tdir)).cameraTimer == .s10, "camera timer choice survives a restart")
        t1.cameraTimer = .off
        t1.save()
        check(Store(persistence: DiskPersistence(dir: tdir)).cameraTimer == .off, "camera timer Off survives a restart")
        t1.cameraTimer = .s5
        t1.requestStartOver(); t1.confirm(); t1.save()
        check(Store(persistence: DiskPersistence(dir: tdir)).cameraTimer == .s5, "start over keeps the camera timer")
        func rewrite(_ edit: (inout [String: Any]) -> Void) {
            let url = DiskPersistence(dir: tdir).dataURL
            var obj = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
            edit(&obj)
            try? JSONSerialization.data(withJSONObject: obj).write(to: url)
        }
        rewrite { $0.removeValue(forKey: "cameraTimer") }
        let old = Store(persistence: DiskPersistence(dir: tdir))
        check(old.cameraTimer == .s3 && old.preset == .hard75, "old data.json without the key loads with a 3 s timer")
        rewrite { $0["cameraTimer"] = 7 }
        let bad = Store(persistence: DiskPersistence(dir: tdir))
        check(bad.cameraTimer == .s3 && bad.preset == .hard75 && bad.today == 1, "unknown camera timer value falls back to 3 s and the file still loads")
        rewrite { $0["cameraTimer"] = "soon" }
        rewrite { $0["cameraTimer"] = 3.5 }
        check(Store(persistence: DiskPersistence(dir: tdir)).cameraTimer == .s3, "a fractional camera timer value falls back to 3 s")
        rewrite { $0["cameraTimer"] = "soon" }
        let junk = Store(persistence: DiskPersistence(dir: tdir))
        check(junk.cameraTimer == .s3 && junk.preset == .hard75 && junk.today == 1, "a non-number camera timer value falls back to 3 s and the file still loads")
        rewrite { $0["cameraTimer"] = NSNull() }
        check(Store(persistence: DiskPersistence(dir: tdir)).cameraTimer == .s3, "a null camera timer value falls back to 3 s")
        var cd = Countdown(seconds: 3)
        let fires = [cd.tick(), cd.tick(), cd.tick(), cd.tick()]
        check(fires == [false, false, true, false] && cd.remaining == 0, "countdown fires once at 0, never early, never twice")
        var zero = Countdown(seconds: 0)
        check(!zero.tick() && zero.remaining == 0 && Countdown(seconds: -4).remaining == 0, "countdown of 0 or less never fires")
        struct Rig { let cam: CameraController; let fake: FakeCaptureSource; let clock: FakeClock }
        func rig(_ inputs: CameraGateInputs? = nil) -> Rig {   // a new fake and clock, and a controller wired to them
            let fake = FakeCaptureSource(), clock = FakeClock()
            if let inputs { fake.inputs = inputs }
            return Rig(cam: CameraController(source: fake, clock: clock.make), fake: fake, clock: clock)
        }
        func liveRig() -> Rig {                                // started and answered ready: phase == .live
            let r = rig()
            r.cam.start()
            r.fake.emit(.ready)
            return r
        }
        let cam = CameraController()
        cam.take(after: 3)
        check(cam.countdown == nil, "take(after:) does nothing when the camera is not live")
        cam.start()   // unbundled: the gate stops before any capture API, so no hardware is touched
        check(cam.phase == .unbundled, "(setup) controller starts without touching the camera")
        cam.take(after: 3)
        check(cam.countdown == nil, "take(after:) does nothing in a phase that is not live")
        cam.stop()
        var r = liveRig()
        r.cam.take(after: 3)
        check(r.cam.countdown == 3, "take(after:) starts the countdown at the chosen seconds")
        r.cam.take(after: 10)
        check(r.cam.countdown == 3, "a second Take during a countdown does not restart it")
        r.clock.beat?()
        check(r.cam.countdown == 2 && r.fake.snapshotRequests == 0, "countdown shows 2 and takes no photo early")
        r.cam.cancelCountdown()
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 0, "Cancel timer stops the countdown and takes no photo")
        r.cam.cancelCountdown()
        check(r.cam.countdown == nil, "cancelling twice is safe")
        r.cam.take(after: 2)
        r.clock.beat?(); r.clock.beat?()
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 1, "the photo is taken when the countdown reaches 0")
        r.clock.beat?()
        check(r.cam.countdown == nil, "a stray tick after the photo does nothing")
        r = liveRig()
        r.cam.take(after: 3)
        r.cam.stop()
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 0, "stop (Cancel, Esc, popover close) cancels the countdown, no photo")
        r.clock.beat?()
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 0, "a late tick after stop takes no photo")
        r.cam.take()
        check(r.fake.snapshotRequests == 0, "take() after stop leaves no snapshot request behind")
        r = liveRig()
        r.cam.take(after: 3)
        r.fake.emit(.failed)
        r.clock.beat?()
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 0, "countdown ends if the camera leaves the live phase")
        r = liveRig()
        r.cam.take(after: 0)
        check(r.cam.countdown == nil && r.fake.snapshotRequests == 1, "timer Off takes the photo at once")
        let realFake = FakeCaptureSource()
        let realCam = CameraController(source: realFake)   // default clock: a real Timer on the main run loop
        realCam.start(); realFake.emit(.ready)
        realCam.take(after: 3)
        let deadline = Date().addingTimeInterval(2.5)
        while realCam.countdown == 3 && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        check(realCam.countdown != nil && realCam.countdown! < 3, "the real clock ticks the countdown down")
        realCam.stop()
        check(realCam.countdown == nil, "the real clock stops when the countdown is cancelled")

        // 4b. Gate and permission paths, through the fake source (no hardware).
        r = rig(denied)
        r.cam.start()
        check(r.cam.phase == .denied && r.fake.starts == 0 && r.fake.accessRequests == 0, "denied: start shows the denied phase and never starts the source")
        r = rig(noDevice)
        r.cam.start()
        check(r.cam.phase == .noDevice && r.fake.starts == 0 && r.fake.accessRequests == 0, "no device: start shows the noDevice phase and never starts the source")
        var unbundledOK = true
        for status in [AVAuthorizationStatus.notDetermined, .authorized] {
            r = rig(unbundled(status))
            r.cam.start()
            unbundledOK = unbundledOK && r.cam.phase == .unbundled && r.fake.starts == 0 && r.fake.accessRequests == 0
        }
        check(unbundledOK, "unbundled: start never starts the source and never asks for access")
        r = rig(go)
        r.cam.start()
        let waiting = r.cam.phase == .requesting && r.fake.starts == 1 && r.fake.accessRequests == 0
        r.fake.emit(.ready)
        check(waiting && r.cam.phase == .live, "authorized: start starts the source once and waits for ready")
        r = rig(ask)
        r.cam.start()
        let asked = r.cam.phase == .requesting && r.fake.accessRequests == 1 && r.fake.starts == 0
        r.fake.answerAccess(true)
        let startedAfterYes = r.fake.starts == 1
        r.fake.emit(.ready)
        check(asked && startedAfterYes && r.cam.phase == .live, "first run asks, and a yes starts the source")
        r = rig(ask)
        r.cam.start()
        r.fake.answerAccess(false)
        check(r.cam.phase == .denied && r.fake.starts == 0, "first run asks, and a no shows the denied phase")
        r = rig(ask)
        r.cam.start(); r.cam.stop()
        r.fake.answerAccess(true)
        let yesAfterStop = r.fake.starts == 0
        r = rig(ask)
        r.cam.start(); r.cam.stop()
        r.fake.answerAccess(false)
        check(yesAfterStop && r.cam.phase != .denied, "an answer to the permission prompt after stop is ignored")
        r = rig(go)
        r.cam.start(); r.cam.start(); r.cam.start()
        check(r.fake.starts == 1 && r.fake.gateReads == 1, "start is idempotent: a second start does not start the source again")

        // 4c. Phase machine and late events, through the fake source (no hardware).
        func capturedRig() -> Rig {                            // live, one Take, the still arrived
            let c = liveRig()
            c.cam.take()
            c.fake.emit(.frame(big))
            return c
        }
        r = liveRig()
        r.cam.take(after: 3)
        r.cam.stop()
        check(r.cam.countdown == nil && r.fake.stops == 1 && r.clock.cancels == 1 && r.fake.snapshotRequests == 0,
              "stop during a countdown cancels it and stops the source once")
        r = liveRig()
        r.cam.take(); r.cam.stop()
        r.fake.emit(.frame(big))
        check(r.cam.captured == nil && r.cam.phase != .captured, "a still that arrives after stop is ignored")
        r = rig(go)
        r.cam.start()
        r.fake.emit(.frame(big))
        check(r.cam.captured == nil && r.cam.phase == .requesting, "a still that arrives when the camera is not live is ignored")
        r = capturedRig()
        check(r.cam.captured === big && r.cam.phase == .captured && r.fake.snapshotRequests == 1, "a still while live is kept and the phase becomes captured")
        check(r.fake.stops == 0, "the controller does not stop the source after a still (the adapter turns the camera light off)")
        r.cam.retake()
        let retaken = r.cam.captured == nil && r.cam.phase == .requesting && r.fake.starts == 2
        r.fake.emit(.ready)
        check(retaken && r.cam.phase == .live, "retake restarts the source and clears the still")
        r = capturedRig()
        r.cam.stop(); r.cam.retake()
        check(r.fake.starts == 1, "retake after stop does not restart the source")
        r = capturedRig()
        r.cam.stop(); r.cam.start()
        check(r.cam.captured == nil && r.cam.phase == .requesting, "start clears an old still")
        r = rig(go)
        r.cam.start()
        r.fake.emit(.failed)
        check(r.cam.phase == .failed, "a failure from the source while starting shows the failed phase")
        r = liveRig()
        r.fake.emit(.failed)
        check(r.cam.phase == .failed, "a runtime error while live shows the failed phase")
        r = liveRig()
        r.cam.stop()
        r.fake.emit(.failed)
        check(r.cam.phase != .failed, "a failure after stop is ignored")
        r = rig(go)
        r.cam.start(); r.cam.take()
        check(r.fake.snapshotRequests == 0, "take() before the camera is live leaves no snapshot request")
        r = rig(go)
        r.cam.start(); r.cam.stop()
        r.fake.emit(.ready)
        check(r.cam.phase == .requesting, "a late ready after stop is ignored")

        // 5. Camera card layout: same height with and without a countdown.
        func cardHeight(_ countdown: Int?, _ scheme: ColorScheme) -> Int {
            let r = ImageRenderer(content: CameraView(habitID: Habit.hard75[5].id, theme: .graphite(scheme), staticCountdown: countdown)
                .environmentObject(Store(persistence: MemoryPersistence())).environment(\.staticRender, true).environment(\.colorScheme, scheme))
            r.scale = 1
            return r.cgImage?.height ?? 0
        }
        let heights = [ColorScheme.light, .dark].flatMap { sc in [nil, 3, 10].map { cardHeight($0, sc) } }
        check(heights.allSatisfy { $0 > 0 } && Set(heights).count == 1, "camera card keeps its height with the countdown on or off (\(heights.first ?? 0) pt)")
    }
}
