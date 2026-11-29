import AVFoundation
import AppKit

/// What the overlay may do, decided before any capture API is touched.
enum CameraGate: Equatable { case unbundled, denied, noDevice, ask, go }

extension CameraGate {
    /// Pure: no AVFoundation calls. An unbundled binary never touches the camera.
    static func gate(bundled: Bool, status: AVAuthorizationStatus, hasDevice: Bool) -> CameraGate {
        if !bundled { return .unbundled }
        switch status {
        case .denied, .restricted: return .denied
        case .notDetermined, .authorized: break
        @unknown default: return .denied
        }
        if !hasDevice { return .noDevice }
        return status == .authorized ? .go : .ask
    }
}

/// Centre-crops to `aspect` (width / height), then flips left to right, like Photo Booth.
/// Never upscales; crop sizes are whole pixels.
func mirroredCrop(_ image: CGImage, aspect: CGFloat) -> CGImage? {
    let w = CGFloat(image.width), h = CGFloat(image.height)
    var cw = w, ch = h
    if w / h > aspect { cw = (h * aspect).rounded(.down) } else { ch = (w / aspect).rounded(.down) }
    cw = max(1, min(w, cw)); ch = max(1, min(h, ch))
    let rect = CGRect(x: ((w - cw) / 2).rounded(.down), y: ((h - ch) / 2).rounded(.down), width: cw, height: ch)
    guard let cropped = image.cropping(to: rect),
          let ctx = CGContext(data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    ctx.translateBy(x: CGFloat(cropped.width), y: 0)
    ctx.scaleBy(x: -1, y: 1)
    ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
    return ctx.makeImage()
}

/// Pure countdown for the self-timer. No timers, no hardware: the controller calls `tick()` once per second.
struct Countdown: Equatable {
    private(set) var remaining: Int

    init(seconds: Int) { remaining = max(0, seconds) }

    /// Counts down one second. Returns `true` exactly once, on the tick that reaches 0.
    mutating func tick() -> Bool {
        guard remaining > 0 else { return false }
        remaining -= 1
        return remaining == 0
    }
}

// MARK: - Live capture

enum CameraPhase: Equatable { case requesting, live, captured, unbundled, denied, noDevice, failed }

/// The three raw facts the permission gate needs. A source reads them; `CameraGate.gate` decides.
struct CameraGateInputs { var bundled: Bool; var status: AVAuthorizationStatus; var hasDevice: Bool }

/// What a source reports. ALL events reach the controller on main.
enum CaptureEvent {
    case ready          // session configured and running (answer to start())
    case frame(NSImage) // the ONE still asked for with requestSnapshot(), already cropped and mirrored
    case failed         // could not configure, could not make the still, or a runtime error
}

/// What the camera card needs from a camera. The real one is `AVFoundationSource`; the selftest uses a fake.
/// Threading contract:
///  - The controller calls every member on main. Members return at once; AV work runs on the adapter's own queue.
///  - `onEvent` and the `requestAccess` completion are ALWAYS called on main. The adapter owns the hop to main.
///  - `onEvent` is set once by the controller (main) and read on main only.
///  - A source may deliver an event late (after the controller called stop()). The controller decides what to do with it.
protocol CaptureSource: AnyObject {
    var onEvent: ((CaptureEvent) -> Void)? { get set }
    var previewSession: AVCaptureSession? { get }       // nil on the fake
    func gateInputs() -> CameraGateInputs               // reads status / bundle / device. No input, no request.
    func requestAccess(_ completion: @escaping (Bool) -> Void)
    func start()                                        // idempotent; answers with .ready or .failed
    func stop()                                         // idempotent; clears a waiting snapshot request; stops the session
    func requestSnapshot()                              // ONE still, answered with .frame or .failed
}

/// Calls `beat` once per second until the returned closure runs. Real: a main run-loop Timer. Test: keeps `beat` and calls it by hand.
typealias CountdownClock = (_ beat: @escaping () -> Void) -> () -> Void

/// Owns the camera card's state. Threading: everything here is main-confined (`phase`, `captured`, `countdown`,
/// `wanted`, `countdownState` and the countdown timer). The source delivers its events on main.
/// Not `@MainActor`: kept as it was when the AV delegate lived here.
final class CameraController: ObservableObject, @unchecked Sendable {
    @Published private(set) var phase: CameraPhase = .requesting
    @Published private(set) var captured: NSImage?
    /// Seconds left on the self-timer. `nil` when no countdown runs.
    @Published private(set) var countdown: Int?

    var previewSession: AVCaptureSession? { source.previewSession }

    private let source: CaptureSource
    private let clock: CountdownClock
    private var wanted = false            // main
    private var countdownState: Countdown? // main
    private var stopBeats: (() -> Void)?  // main

    init(source: CaptureSource = AVFoundationSource(), clock: @escaping CountdownClock = CameraController.systemClock) {
        self.source = source
        self.clock = clock
        source.onEvent = { [weak self] in self?.handle($0) }
    }

    /// Idempotent. Call on main when the overlay opens.
    func start() {
        guard !wanted else { return }
        wanted = true
        phase = .requesting
        captured = nil
        let g = source.gateInputs()
        switch CameraGate.gate(bundled: g.bundled, status: g.status, hasDevice: g.hasDevice) {
        case .unbundled: phase = .unbundled
        case .denied: phase = .denied
        case .noDevice: phase = .noDevice
        case .go: source.start()
        case .ask:
            source.requestAccess { granted in
                guard self.wanted else { return }
                if granted { self.source.start() } else { self.phase = .denied }
            }
        }
    }

    /// Idempotent. Call on main when the overlay closes or the popover disappears.
    func stop() {
        wanted = false
        cancelCountdown()
        source.stop()
    }

    func take() {
        // `wanted` closes a race: a late take() after stop() would leave `wantsSnapshot` set for the next session.
        guard wanted, phase == .live else { return }
        source.requestSnapshot()
    }

    /// Starts the self-timer, then takes the photo at 0. `seconds <= 0` takes the photo now. Call on main.
    func take(after seconds: Int) {
        guard phase == .live, countdownState == nil else { return }
        guard seconds > 0 else { take(); return }
        countdownState = Countdown(seconds: seconds)
        countdown = seconds
        stopBeats = clock { [weak self] in self?.tickCountdown() }
    }

    static func systemClock(_ beat: @escaping () -> Void) -> () -> Void {
        let t = Timer(timeInterval: 1, repeats: true) { _ in beat() }
        RunLoop.main.add(t, forMode: .common)
        return { t.invalidate() }
    }

    /// Idempotent. Stops a running countdown. No photo is taken.
    func cancelCountdown() {
        stopBeats?()
        stopBeats = nil
        countdownState = nil
        countdown = nil
    }

    /// One second passed.
    private func tickCountdown() {
        guard wanted, phase == .live, var state = countdownState else { cancelCountdown(); return }
        let fire = state.tick()
        countdownState = state
        if fire { cancelCountdown(); take() } else { countdown = state.remaining }
    }

    func retake() {
        guard wanted else { return }
        cancelCountdown()
        captured = nil
        phase = .requesting
        source.start()
    }

    /// Main. A source may deliver late: every case checks `wanted` (and the phase) as the old hop-to-main blocks did.
    private func handle(_ event: CaptureEvent) {
        switch event {
        case .ready: if wanted && phase == .requesting { phase = .live }
        case .frame(let image):
            guard wanted, phase == .live else { return }
            captured = image
            phase = .captured
        case .failed: if wanted { phase = .failed }
        }
    }
}
