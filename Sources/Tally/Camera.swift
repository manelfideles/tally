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

/// Owns the capture session. Threading: `session` is touched only on `queue` (serial); `phase` and `captured`
/// are written only on main; `wanted`, `countdown` and the countdown timer are main-confined; `configured` and `wantsSnapshot` are queue-confined.
/// Not `@MainActor`: the AV delegate protocol is non-isolated.
final class CameraController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    @Published var phase: CameraPhase = .requesting
    @Published var captured: NSImage?
    /// Seconds left on the self-timer. `nil` when no countdown runs.
    @Published var countdown: Int?

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "tally.camera.session")
    private let ciContext = CIContext()
    private var wanted = false            // main
    private var countdownState: Countdown? // main
    private var countdownTimer: Timer?    // main
    private var configured = false        // queue
    private var wantsSnapshot = false     // queue
    private var errorObserver: NSObjectProtocol?

    override init() {
        super.init()
        errorObserver = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
            guard let self, self.wanted else { return }
            self.phase = .failed
        }
    }

    deinit {
        if let errorObserver { NotificationCenter.default.removeObserver(errorObserver) }
        let s = session
        queue.async { if s.isRunning { s.stopRunning() } }
    }

    /// Idempotent. Call on main when the overlay opens.
    func start() {
        guard !wanted else { return }
        wanted = true
        phase = .requesting
        captured = nil
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        // Unbundled: decide before any capture API (device lookup, input, request) is touched.
        let bundled = Bundle.main.bundleIdentifier != nil
        let hasDevice = bundled && AVCaptureDevice.default(for: .video) != nil
        switch CameraGate.gate(bundled: bundled, status: status, hasDevice: hasDevice) {
        case .unbundled: phase = .unbundled
        case .denied: phase = .denied
        case .noDevice: phase = .noDevice
        case .go: startSession()
        case .ask:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard self.wanted else { return }
                    if granted { self.startSession() } else { self.phase = .denied }
                }
            }
        }
    }

    /// Idempotent. Call on main when the overlay closes or the popover disappears.
    func stop() {
        wanted = false
        cancelCountdown()
        let s = session
        queue.async { self.wantsSnapshot = false; if s.isRunning { s.stopRunning() } }
    }

    func take() {
        // `wanted` closes a race: a late take() after stop() would leave `wantsSnapshot` set for the next session.
        guard wanted, phase == .live else { return }
        queue.async { self.wantsSnapshot = true }
    }

    /// For the selftest: whether a snapshot is waiting for the next frame. Blocks until the queue is idle.
    var snapshotRequested: Bool { queue.sync { wantsSnapshot } }

    /// Starts the self-timer, then takes the photo at 0. `seconds <= 0` takes the photo now. Call on main.
    func take(after seconds: Int) {
        guard phase == .live, countdownState == nil else { return }
        guard seconds > 0 else { take(); return }
        countdownState = Countdown(seconds: seconds)
        countdown = seconds
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tickCountdown() }
        RunLoop.main.add(t, forMode: .common)
        countdownTimer = t
    }

    /// Idempotent. Stops a running countdown. No photo is taken.
    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownState = nil
        countdown = nil
    }

    /// One second passed. Internal so the selftest can drive it without waiting.
    func tickCountdown() {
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
        startSession()
    }

    private func startSession() {
        queue.async {
            if !self.configured {
                guard self.configure() else { DispatchQueue.main.async { if self.wanted { self.phase = .failed } }; return }
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { if self.wanted && self.phase == .requesting { self.phase = .live } }
        }
    }

    /// Queue only.
    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        return true
    }

    // Runs on `queue`.
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard wantsSnapshot, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        wantsSnapshot = false
        guard let raw = ciContext.createCGImage(CIImage(cvPixelBuffer: buffer), from: CIImage(cvPixelBuffer: buffer).extent),
              let img = mirroredCrop(raw, aspect: 4.0 / 3.0) else {
            DispatchQueue.main.async { if self.wanted { self.phase = .failed } }
            return
        }
        let ns = NSImage(cgImage: img, size: NSSize(width: img.width, height: img.height))
        DispatchQueue.main.async {
            guard self.wanted, self.phase == .live else { return }
            self.captured = ns
            self.phase = .captured
        }
        // LED off while the still is shown. Hop out of the callback first: stopRunning inside it can deadlock.
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }
}
