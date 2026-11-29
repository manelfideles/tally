# 0004 — Camera timer

- Status: accepted
- Date: 2026-11-29
- Ticket: TALLY-9

## Context
A person who takes a progress photo with the webcam needs time to step back and pose. **Take** used to take the photo at once. The camera card needs a self-timer.

## Decision
- **Choices.** Off, 3 s, 5 s, 10 s. The default is 3 s, also for existing `data.json` files. `CameraTimer` is an `Int` enum. The raw value is the number of seconds.
- **Persistence.** `TallyData.cameraTimer` holds plain seconds. It is optional, so old files (no key) load and map to 3 s. It is not stored as `CameraTimer?`, and not as a plain `Int?` either. Both would make the whole `data.json` fail to decode on a bad value (`7`, `"soon"`, `3.5`), and `Storage.load` would then fall back to the older backup and lose recent logs. The field uses `LenientInt`, which decodes any bad value to `nil`. `CameraTimer(saved:)` maps `nil` and unknown seconds to 3 s. No schema bump. **Start over** does not touch the setting, like reminders.
- **Countdown logic.** `Countdown` is a pure struct (`remaining`, `tick()` returns `true` once, at 0). It has no timer and no hardware, so the selftest covers it, like `CameraGate`.
- **Controller.** `CameraController.take(after:)` starts a 1 s `Timer` on the main run loop when seconds are above 0 and the phase is `.live`. At 0 it calls `take()`. `cancelCountdown()` is called from `stop()` and `retake()`, and when a tick finds that the camera is no longer live. A second **Take** during a countdown does nothing. `take()` now also checks `wanted`. Before, a late `take()` after `stop()` could leave `wantsSnapshot` set, and the next session would take a photo at once.
- **View.** A row of four chips sits between the preview and the buttons. They are drawn from shapes because a native `Picker` or `Menu` does not render in `ImageRenderer` (screenshots and the layout check). The row has a fixed height. When the camera shows a message (no permission, no device, not bundled, failed), the row is hidden but keeps its space, so the card never changes height. During a countdown the chips are disabled and **Take** becomes **Cancel timer**. Each chip has an accessibility label and a selected value.
- **Digit.** The countdown number is an overlay on the preview area, outside the `scaleEffect(x: -1)` that mirrors the preview. It is not mirrored.
- **Stop paths.** The countdown ends, and no photo is saved, on **Cancel timer**, **Cancel**, Esc, and when the popover or overlay closes. **Retake** shows the live preview and waits for a new **Take**. There is no auto-repeat.

## Consequences
- **The camera light stays on during the countdown.** ADR 0002 turns the light off only after a photo. That does not change. The light is on while the countdown runs, and goes off when the photo is taken.
- Clicking away during a countdown closes the popover and cancels it. This is the current popover behaviour. A user who steps away to pose may hit it, for example when the first macOS permission prompt takes focus.
- `Store` gains one published property. `CameraView` gains a `staticCountdown` input that only snapshots and the layout check use.
- `LenientInt` can be reused for any later setting that must fall back to a default instead of losing the file.
- The countdown and the real camera can be checked end to end only from the installed app (`make install`).

## Alternatives considered
- A `Menu` or `Picker` for the choice — takes two clicks, and does not render in screenshots.
- `CameraTimer?` or `Int?` in `TallyData` — one bad value loses the whole file (see Persistence).
- Turning the camera light off during the countdown — would add a session restart and delay, and break the preview the person uses to pose.
- Shutter sound, screen flash or voice countdown, a custom number of seconds, a timer for file upload, and a per-habit timer — out of scope for this ticket.
