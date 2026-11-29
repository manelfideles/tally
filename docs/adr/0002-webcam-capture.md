# 0002 — Webcam capture

- Status: accepted
- Date: 2026-11-29
- Ticket: #3

## Context
The camera button on a photo habit was a stub. The app is a menu bar popover (`MenuBarExtra`, `.window` style), built with SwiftPM only. It is not sandboxed and does not use the hardened runtime. The popover closes when it loses focus. `make run` starts an unbundled binary, and that must not crash.

## Decision
- **Frame source.** Use `AVCaptureVideoDataOutput`, not `AVCapturePhotoOutput`. The saved photo is a frame the preview already showed. There is no shutter delay and no per-capture delegate. The cost is resolution: the `.high` preset, about 1280x720. This is enough, and `compressedJPEG` caps photos at 2048 px.
- **Mirroring.** The live preview is flipped in SwiftUI (`scaleEffect(x: -1)`), not with `isVideoMirrored`, because the connection may not exist before the session has an input. The saved image goes through the pure function `mirroredCrop`: centre-crop to 4:3 (the preview box), then flip left to right. Preview, frozen frame and file are the same picture. The function has selftest checks.
- **Threading.** One private serial queue runs session start, stop, configuration and the sample delegate. `CameraController` is `@unchecked Sendable` and is not `@MainActor`, because the AV delegate protocol is non-isolated. `phase` and `captured` are written on main only. A frame becomes a `CGImage` only after Take.
- **LED policy.** On Take the session stops, so the camera light goes off while the still is shown. Retake restarts it. `stopRunning` is called after the delegate callback returns, not inside it.
- **Hosting.** The overlay is an in-popover card with a scrim, like `ConfirmCard`. No sheet, panel or extra window: those take key focus and close the popover.
- **Stop paths.** The session stops on Cancel, on Use photo, when the overlay leaves the tree, and when the popover disappears (`TrackerView` calls `store.cancelCamera()` in `onDisappear`). `stop()` is idempotent. The fallback (watch window occlusion state) is not built. It is needed only if the manual check shows the light stays on after the popover closes. Manual result: not verified at the time of writing.
- **Day lock.** `Store.select` does nothing while the camera is open. Arrow keys cannot move the selected day, so the photo cannot be saved on the wrong day.
- **Unbundled guard.** A pure gate (`CameraGate.gate`) decides before any capture API is called. An unbundled binary never requests access, never looks up a device and never starts a session. Reason: a binary run from a terminal makes the terminal the TCC "responsible process", and macOS can kill the process if that terminal has no camera usage description. The overlay shows a message that asks for `make install`. There is no environment-variable override.
- **Permission.** Not determined: ask. Denied or restricted: message and an "Open Settings" button (`Privacy_Camera`). No device: message.
- **No entitlement.** The app is ad-hoc signed, not sandboxed and not hardened. `NSCameraUsageDescription` is already in `Info.plist`. A notarized, hardened build would need the `com.apple.security.device.camera` entitlement.

## Consequences
- Camera behaviour can be tested only from the installed app, not from `make run`.
- The first permission prompt can take focus and close the popover. The overlay is cancelled. After the user allows access, the next click works.
- Ad-hoc signing changes the code hash on each build, so macOS may ask for permission again after a rebuild. `tccutil reset Camera com.manelfideles.tally` resets the state.
- The photo resolution is the session preset, not the sensor's still resolution.
- `Store` gains a small, contiguous block (`cameraHabit`, `openCamera`, `cancelCamera`, `useCameraPhoto`) plus the `select` guard.

## Alternatives considered
- `AVCapturePhotoOutput` — adds shutter latency, per-capture settings and delegate lifetime, and the photo can differ from the preview.
- `connection.isVideoMirrored` — depends on connection support and timing; the SwiftUI flip is deterministic.
- A separate window or sheet — steals key focus and closes the `.window` popover.
- An environment override to allow the camera when unbundled — can crash the process through TCC on the terminal; the epic requires safe degradation.
