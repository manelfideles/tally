import AVFoundation
import AppKit

/// The real camera. Threading: `session` is touched only on `queue` (serial); `configured` and `wantsSnapshot` are queue-confined.
/// `onEvent` and the access completion are called on main. The controller calls every member on main.
/// Not `@MainActor`: the AV delegate protocol is non-isolated.
final class AVFoundationSource: NSObject, CaptureSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onEvent: ((CaptureEvent) -> Void)?   // main
    var previewSession: AVCaptureSession? { session }

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "tally.camera.session")
    private let ciContext = CIContext()
    private var configured = false        // queue
    private var wantsSnapshot = false     // queue
    private var errorObserver: NSObjectProtocol?

    override init() {
        super.init()
        errorObserver = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
            self?.onEvent?(.failed)
        }
    }

    deinit {
        if let errorObserver { NotificationCenter.default.removeObserver(errorObserver) }
        let s = session
        queue.async { if s.isRunning { s.stopRunning() } }
    }

    func gateInputs() -> CameraGateInputs {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        // Unbundled: decide before any capture API (device lookup, input, request) is touched.
        let bundled = Bundle.main.bundleIdentifier != nil
        let hasDevice = bundled && AVCaptureDevice.default(for: .video) != nil
        return CameraGateInputs(bundled: bundled, status: status, hasDevice: hasDevice)
    }

    func requestAccess(_ completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func stop() {
        let s = session
        queue.async { self.wantsSnapshot = false; if s.isRunning { s.stopRunning() } }
    }

    func requestSnapshot() {
        queue.async { self.wantsSnapshot = true }
    }

    /// For the selftest: whether a snapshot is waiting for the next frame. Blocks until the queue is idle.
    var snapshotRequested: Bool { queue.sync { wantsSnapshot } }   // TRANSITIONAL — removed in S2

    func start() {
        queue.async {
            if !self.configured {
                guard self.configure() else { DispatchQueue.main.async { self.onEvent?(.failed) }; return }
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.onEvent?(.ready) }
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
            DispatchQueue.main.async { self.onEvent?(.failed) }
            return
        }
        let ns = NSImage(cgImage: img, size: NSSize(width: img.width, height: img.height))
        DispatchQueue.main.async { self.onEvent?(.frame(ns)) }
        // LED off while the still is shown. Hop out of the callback first: stopRunning inside it can deadlock.
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }
}
