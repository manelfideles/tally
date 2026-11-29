# 0001 — Reminder notifications

- Status: accepted
- Date: 2026-11-29
- Ticket: #2

## Context
Tally saved reminders and showed them in Setup, but never alerted the user.
The app has two ways to run. `make run` starts an unbundled binary with no bundle id. In that binary, `UNUserNotificationCenter` raises an exception. `make app` builds a bundled, ad-hoc signed `Tally.app` where it works.
The self-test also runs unbundled, so the planning logic must not need the notification center.

## Decision
- Use `UserNotifications`. Local alerts need no plist key.
- Use non-repeating calendar triggers for the next 7 days (today + 6), one per active reminder per day. Cap the total at 60, because the system limit is 64. When there are too many, keep the earliest and drop the latest days.
- A pure `ReminderPlanner` decides what to schedule. It takes plain values (reminders, `now`, calendar, left habits) and returns `PlannedNotification` values. The self-test checks it with a fixed clock and a UTC calendar.
- A non-repeating trigger can skip a complete day and can carry live text. Today's alert reads "Left today: Water, Read" (3 titles at most, then "+N more"). Future days read "N habits to log today." Today's alerts are not scheduled when today is complete.
- The planner stops at the challenge end date, because `Store.today` clamps at day 75. It returns nothing when there are no habits.
- Reschedule is a full replace: remove every pending `tally.reminder.*` request, then add the plan. A generation counter drops stale completions.
- Reschedule runs behind a 1 s debounce on `objectWillChange`. The debounce lets the state settle, because `objectWillChange` fires before the change. The new plan is compared with the last one, so UI-only changes do nothing. Day change and time zone change force a reschedule, because the plan can look equal while real fire times differ.
- Only `ReminderAlerts` calls `UNUserNotificationCenter`. Every entry point checks `Bundle.main.bundleIdentifier != nil` first.
- `Store.alertStatus` defaults to `.unknown`, not `.unbundled`. Snapshots and self-test stores then show no hint, and `setup.png` stays unchanged. Only `Store.live.startReminders()` sets the real status.
- Permission is requested lazily: only when at least one reminder is on and the status is `.notDetermined`, at most once per launch. If no reminder is on, Tally never asks.
- When permission is not granted, Tally removes its pending requests. Setup shows a one-line hint, plus an "Open Settings" button when denied, and an install hint when unbundled. The hint adds height only in those states, and Setup stays scroll-free (a self-test measures it).
- `AppDelegate` is the `UNUserNotificationCenterDelegate` and shows banner and sound while the app is active. It starts alerts at launch, not when the popover first opens, because the popover is created lazily.

## Consequences
- Tally stays quiet on a complete day, and today's alert says what is left.
- Alerts stop if Tally is not opened for more than 7 days. There is no top-up while the app is closed.
- A reminder inside a daylight-saving gap is not handled. The system's trigger matching decides.
- Already delivered alerts stay in Notification Center after the user logs a habit.
- Setup grows by at most 56 pt, and only in the denied and unbundled states (measured: baseline 586 pt, denied 642 pt, unbundled 620 pt).
- Banner delivery under ad-hoc signing is not verified by the agent. The manual check is pending: install the app, grant permission, add a reminder 2 minutes ahead, and watch for the banner. If the system refuses to deliver for ad-hoc signed bundles, a later record must supersede this one.

## Alternatives considered
- Repeating daily triggers — they can not skip a complete day and can not change the body.
- An in-app `Timer` — it stops when the app quits and leaves nothing in Notification Center.
- `NSUserNotification` — deprecated.
- A background agent or daemon — too heavy for a local-only menu bar app.
