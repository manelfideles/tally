# 0008 — Camera capture seam

- Status: accepted
- Date: 2026-11-29
- Ticket: #16

## Context
`CameraController` did six jobs. It held the permission gate, the phase machine, the self-timer, the `AVCaptureSession`, the snapshot flag and the AV delegate callback. State lived on two threads: `phase`, `captured`, `wanted` and the countdown on main; `session`, `configured` and `wantsSnapshot` on a private queue. The selftest reached in to test the phase machine. It wrote `phase`, called `tickCountdown`, and read a `queue.sync` hook that existed only for tests. The race fixed in TALLY-9 (a late `take()` after `stop()`) was a bug of this shape: two threads, one module, no place to test it.

## Decision
- **Seam.** `CaptureSource` is the interface to a camera: `gateInputs()`, `requestAccess`, `start()`, `stop()`, `requestSnapshot()`, `previewSession`, and one `onEvent` callback. Events are `.ready`, `.frame(NSImage)` and `.failed`. There are two adapters: `AVFoundationSource` (the real one) and a fake in `CameraSelfTest`.
- **Controller.** `CameraController` keeps `phase`, `captured`, `countdown`, `wanted`, `Countdown` and the countdown beats, all on main. It makes the gate decision with the pure `CameraGate.gate`, from inputs the source reads. `phase`, `captured` and `countdown` are `private(set)`.
- **Threading.** The controller receives every event on main. The adapter owns the hop to main. The `wanted` guards run in the controller (`handle(_:)` and the access completion) exactly where the old hop blocks ran, with the same conditions. The queue rules (`session`, `configured` and `wantsSnapshot` on the serial queue; the delegate runs on it) are in the adapter's doc comments and stay true. Neither class is `@MainActor`; both stay `@unchecked Sendable`, as before.
- **Verbatim move.** The AVFoundation code moved to `AVFoundationSource.swift` without change, except edits that the seam forces: the hop-to-main blocks now call `onEvent`, and the `wanted` and `phase` checks moved into the controller. ADR 0002 still holds: the LED goes off after the photo because the adapter stops the session after it delivers the still, and it hops out of the delegate callback first. The controller does not stop the source after a still.
- **Preview.** `CameraView` gets the session from `CameraController.previewSession`, which is the adapter's session (and `nil` on the fake).
- **Countdown ticks.** The controller asks a `CountdownClock` for one beat per second. The default is a `Timer` on the main run loop, as before. A test passes a clock it can beat by hand. `tickCountdown` is private.
- **Unchanged.** `Countdown`, `CameraGate`, `mirroredCrop`, `CameraPhase`, ADR 0004 countdown rules. No user-visible change.

## Before / after

```mermaid
flowchart LR
    View[CameraView] -->|start, stop, take, retake, phase, session| Ctl["CameraController<br/>phase, captured, countdown, wanted<br/>session, queue, configured, wantsSnapshot<br/>AV delegate, runtime-error observer"]
    Ctl --> AV[AVFoundation]
    Ctl --> Gate[CameraGate]
    Ctl --> CD[Countdown]
    Ctl --> Crop[mirroredCrop]
    Ctl --> Timer[Timer]
    Test[CameraSelfTest] -.->|writes phase, calls tickCountdown, queue.sync hook| Ctl
```

```mermaid
flowchart LR
    View[CameraView] -->|start, stop, take, retake, phase, previewSession| Ctl["CameraController<br/>phase, captured, countdown, wanted"]
    Ctl --> Src{{CaptureSource}}
    Ctl --> Gate[CameraGate]
    Ctl --> CD[Countdown]
    Ctl --> Clk{{CountdownClock}}
    Src --> Real["AVFoundationSource<br/>session, queue, configured, wantsSnapshot, ciContext, observer"]
    Src --> Fake[Fake source in selftest]
    Real --> AV[AVFoundation]
    Real --> Crop[mirroredCrop]
    Clk --> Sys[systemClock: Timer]
    Clk --> FakeClk[Fake clock in selftest]
    Test[CameraSelfTest] --> Ctl
    Test --> Fake
    Test --> FakeClk
```

**What was wrong.** `CameraController` was a shallow module with a huge interface: the phase machine, two threads, the AV session and the AV delegate all sat in one class, and tests had to reach into its private state. There was no seam, so nothing varied across one, and locality was poor: a race between main and the queue could only be found by reading both halves together. **How this solves it.** `CaptureSource` is a real seam with two adapters (real and fake). The phase machine is now one main-confined module that tests drive through that seam, so a late callback is a test, not a manual check. The AV code and its queue rules are in one adapter that does not know the phase machine.

## Consequences
- The phase machine, the `wanted` race guards, the permission paths and the countdown run in the gate. Before, only the pure pieces did.
- **Real-hardware behaviour is NOT covered by the gate.** The gate has no camera. `AVFoundationSource` is a verbatim move and has no automated test. Manual checks (need a person, from the installed app after `make install`):
  - live preview shows and is mirrored;
  - Take with the timer Off, and with 3, 5 and 10 s;
  - the countdown digit runs, and Cancel timer takes no photo;
  - the still shows after the photo, and the camera light goes off then;
  - Retake restarts the preview and the light;
  - Use photo saves the photo and closes the card; Cancel saves nothing;
  - Esc and closing the popover close the card and turn the light off, also during a countdown;
  - first run: the permission prompt; denied shows the message and the Settings button.
- The adapter's rule "stop clears a waiting snapshot request on the queue" has no automated test. The test hook that read it is gone.
- `CameraView` changes by two tokens (`previewSession`, optional session).
- Known, not changed: a controller freed during a countdown leaves its repeating timer firing as a no-op.
- Domain terms for CONTEXT.md (orchestrator): **Capture source** — the seam under the camera card: the real webcam, or a fake in the selftest.

## Alternatives considered
- Keep the hooks and add more tests — leaves the queue and the phase machine in one module, and keeps test-only members in production.
- Make `CameraController` `@MainActor` — cannot be proven safe without running the build; the isolation did not need to change for this seam.
- A delegate protocol instead of an `onEvent` closure — one more type to fake, no gain.
- Keep `tickCountdown` internal for tests — the entry exists for tests. An injected clock keeps production code and the test on the same path.
- Report a finished `CameraGate` from the source — would skip the pure gate in tests; inputs let the real gate run.
