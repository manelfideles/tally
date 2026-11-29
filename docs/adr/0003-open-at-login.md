# 0003 — Open at login

- Status: accepted
- Date: 2026-11-29
- Ticket: #4

## Context
The user must start Tally by hand after every login. macOS 13+ offers `SMAppService` for this. Tally is built
with SwiftPM and the Command Line Tools only (no Xcode). `make run` starts a bare binary with no bundle
(`Bundle.main.bundleIdentifier == nil`), so every feature must degrade safely there. Setup must never scroll,
with a height budget of 720 pt at width 600.

## Decision
- Use `SMAppService.mainApp`. It needs no entitlement and no Info.plist key.
- The system status is the only source of truth. Nothing is saved in `data.json`, and `Store` is untouched.
  The status is read when Setup appears, when the app becomes active again, and after every toggle.
  There is no timer and no polling.
- A `LoginService` protocol is the seam. There are three implementations: `SystemLoginService` (the only code
  that names `SMAppService.mainApp`), `UnbundledLoginService`, and a fake in selftest.
- Unbundled is detected with `Bundle.main.bundleIdentifier == nil` before any `SMAppService` call. In that case
  the system service is never created. The row shows a disabled switch and "Install Tally.app (make install) to enable."
- A pure `LoginUI.make(status:error:)` maps state to what the row shows. Selftest asserts every row.
- The switch is a custom themed control made of SwiftUI shapes, so `ImageRenderer` can draw it
  (AppKit `Toggle` cannot be drawn there).
- `.requiresApproval` counts as "on" (the item is registered), shows a hint and an "Open Login Items" button.
- Errors from register/unregister show as one inline line. The error replaces the hint, so there is one text slot
  and the height budget holds.
- The row sits in a "General" section at the foot of the **right** column. It first went into the left column's
  Challenge section, but once merged with TALLY-2 the worst real state (alerts denied + login approval error)
  measured 752 pt, over the 720 pt budget. The right column is the shorter one, so there the row and its hints
  add no height: the same worst state measures 642 pt (epic integration check in `Dev/LoginSelfTest.swift`).

## Consequences
- No persisted flag, so no drift from the real state. The state can change outside the app, so Tally re-reads it.
- A real register needs an installed bundle in a normal location (`make install`).
- Measured Setup height (width 600, 3 default reminders, light and dark, Custom and 75 Hard):
  baseline before the row 586 pt; enabled or disabled 624; notFound or unbundled 658; requiresApproval 682;
  requiresApproval with a long error 696 (worst case, 24 pt under 720). Selftest guards all 24 combinations.
- Known limit, older than this change: each extra reminder adds about 72 pt to the left column. The guard uses
  the default 3 reminders. Not fixed here.
- Manual, NOT verified (would change the user's login items; done only by build, selftest, `make app`, and a
  5 s unbundled launch that stayed alive):
  - register and unregister from `~/Applications/Tally.app`, and the item appearing in System Settings;
  - the requiresApproval hint and "Open Login Items" button;
  - the switch following a change made in System Settings after the app becomes active;
  - `onAppear` firing when the popover re-opens (if not, the app-active and toggle refreshes are the fallback);
  - behaviour of an ad-hoc signed app, where `register()` may return an error (shown inline);
  - dark scheme switch contrast on a real display.

## Alternatives considered
- `LSSharedFileList` or a hand-written LaunchAgent plist — deprecated or hand-rolled, no approval flow.
- Persisting a flag in `data.json` — drifts from the real system state.
- AppKit `Toggle` — cannot render in `ImageRenderer`, so screenshots would break.
- A separate "Startup" section — about 36 pt more height.
- Polling the status with a timer — wasteful; refresh on appear, activate and toggle is enough.
