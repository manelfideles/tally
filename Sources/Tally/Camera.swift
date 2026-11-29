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
