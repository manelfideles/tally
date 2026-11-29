# 0007 — Reminder scheduler seam

- Status: accepted
- Date: 2026-11-29
- Ticket: #15

Amends [0001](0001-reminder-notifications.md) on three lines (see Decision). ADR 0001 itself is not edited.

## Context
`ReminderAlerts` is a state machine. It decides when to ask for permission, when to clear pending alerts, when to skip an equal plan, and which call wins.
Before this change it held a weak `Store`, watched `store.objectWillChange`, read the plan and the active reminders from `Store`, wrote `Store.alertStatus`, and called `UNUserNotificationCenter` itself. It also checked `Bundle.main.bundleIdentifier` in every entry point.
The self-test runs unbundled, so none of this could run there. Only the pure `ReminderPlanner` had checks. The rules in ADR 0001 (ask once, clear when not allowed, newest call wins, force on day change) had no test.
`LoginService` (ADR 0003) already shows the fix: a protocol, one system adapter, and a fake in the self-test.

## Decision
- A `NotificationService` protocol is the seam. It has five members: read the status, request permission, list pending ids, remove pending ids, add one alert. It names no `UserNotifications` type. It uses only `AlertStatus` and `PlannedNotification`.
- Every completion on the protocol runs on the main thread. The adapter hops there. The scheduler has no `DispatchQueue.main.async`.
- `SystemNotificationService` (`SystemNotifications.swift`) is the only code that names `UNUserNotificationCenter` or imports `UserNotifications`. It maps the system status with `AlertStatus.from` (still pure and tested), builds each request in a pure `makeRequest`, and holds the banner delegate. The delegate moved here from `AppDelegate`.
- The fake `FakeNotificationService` in `Dev/ReminderSelfTest.swift` is the second adapter. It makes the seam real. It can answer at once or hold answers, so a test can prove that the newest call wins.
- `ReminderInput` is a struct of three closures: `plan`, `anyReminderOn`, `report`. The scheduler reads the model only through it. `plan` is read when a pass runs, after the 1 s debounce, not pushed in earlier.
- The scheduler has explicit entry points: `refreshStatus()`, `pass(force:)`, `noteTrigger(force:)` and `settle()`. `noteTrigger` is one event before the debounce. `settle` is the debounce firing. The sticky force flag can now be tested without a timer.
- Combine and `NSApplication` live only in `start(changes:)`. It takes an `AnyPublisher<Void, Never>` of "the model will change", so the scheduler never names `Store`.
- The bundle check happens once, in `Store.startReminders`. Unbundled, no service and no scheduler are created, `alertStatus` is `.unbundled`, and `refreshAlertStatus()` does nothing. The three `isBundled` guards inside `ReminderAlerts` are gone.
- The type keeps the name `ReminderAlerts`. An unchanged check and `SetupView` use that name. In prose it is "the reminder scheduler".
- `ReminderAlerts` publishes the status only when it changes. `Store` keeps its own equality guard, so an equal value never fires `objectWillChange`.

This record amends ADR 0001 on these lines:
- "Only `ReminderAlerts` calls `UNUserNotificationCenter`" becomes: only `SystemNotificationService` does.
- "`AppDelegate` is the `UNUserNotificationCenterDelegate`" becomes: the adapter holds the delegate. `AppDelegate` keeps the activation policy, `startReminders()` and save on quit.
- "Every entry point checks `Bundle.main.bundleIdentifier != nil` first" becomes: the owner checks once, before it builds the scheduler.

All other rules in ADR 0001 stay. They are unchanged in code: same ids, 7-day window, cap of 60, 1 s debounce, ask once per launch, generation guard, remove then add.

## Consequences
- The state machine is tested with no Combine timing, no `NSApp` and no bundle. The reminders suite has 26 new `reminder scheduler:` and `reminder request:` checks. Breaking a rule on purpose (ask-once flag, generation guard, id prefix, plan reset on status change, force flag) made a check fail each time.
- The 1 s debounce and the Combine wiring in `start(changes:)` stay untested. They are about ten lines of glue. The manual check covers them.
- The real center still has no automatic test. The adapter is thin, and `makeRequest` is checked directly.
- The type-level cycle between `Store` and `ReminderAlerts` is gone: `Notifications.swift` no longer names `Store`. One weak edge remains, inside the closures that `Store` builds, because `Store` still owns the scheduler. Moving the owner to `AppDelegate` would also change `SetupView`, so it was not done.
- Nuance, not reachable: if the `Store` were freed, the closures would return `[]` and `false`. Before, `pass` returned early. Only `Store.live`, which lives for the whole run, starts alerts.
- The delegate timing is unchanged. The adapter is built inside `startReminders()`, in the same run-loop turn where `AppDelegate` used to set the delegate. It is still bundled-only.
- `ReminderAlerts.isBundled` stays. The same bundle-id check in other files is out of scope.
- No new domain term for `CONTEXT.md`. "Seam" and "adapter" are architecture words. The orchestrator adds the `0007` row to `docs/adr/README.md`.
- Manual, NOT verified by the agent (needs a person): in the installed app, the first launch asks permission once; reminders still arrive; the banner still shows while Tally is the active app; after a denial in System Settings, Setup shows the hint and pending alerts are gone.

## Alternatives considered
- A protocol on `Store` instead of closures — it adds members to `Store`, and `reminderPlan(now:)` has a default argument that a protocol cannot match.
- Scheduler owned by `AppDelegate` — it changes `SetupView` and still needs a route for the status.
- An `UnbundledNotificationService` — a third adapter that nobody varies. It would also change what `alertStatus` means unbundled.
- `UNNotificationRequest` in the protocol — it leaks system types into the scheduler module.
- Rename to `ReminderScheduler` — needless churn, and it forces an edit to an unchanged check.
- Keep the delegate on `AppDelegate` — the center would be named in two files.

## Before / after

Before: `ReminderAlerts` and `Store` knew each other, and `ReminderAlerts` called the system center itself. `AppDelegate` also named the center. The interface of the scheduler was the whole app plus the OS, so the state machine ran only in a bundled app and no test could reach it (low leverage, poor locality).

```mermaid
flowchart LR
  AppDelegate -->|startReminders| Store
  AppDelegate -->|is the UN delegate| UNC["UNUserNotificationCenter"]
  Store -->|creates and owns| ReminderAlerts
  ReminderAlerts -->|"weak store: reads plan and reminders, writes alertStatus, watches objectWillChange"| Store
  ReminderAlerts -->|calls directly, bundled only| UNC
  ReminderAlerts --> ReminderPlanner
  SetupView -->|alertStatus, refreshAlertStatus| Store
  SetupView -->|openSystemSettings| ReminderAlerts
```

After: a `NotificationService` seam and a three-closure `ReminderInput` shrink the interface to what the scheduler needs. Only the system adapter names the center. A fake adapter lets the self-test drive every rule with no Combine timing and no bundle.

```mermaid
flowchart LR
  AppDelegate -->|startReminders| Store
  Store -->|"creates and owns, passes input and changes"| ReminderAlerts
  Store -->|creates| SysSvc["SystemNotificationService"]
  Store -.->|"weak closures: plan, anyReminderOn, report"| Input["ReminderInput"]
  Input --> ReminderAlerts
  ReminderAlerts -->|seam| NS{{"NotificationService"}}
  NS --- SysSvc
  NS --- Fake["FakeNotificationService in selftest"]
  SysSvc -->|"the only caller, also the banner delegate"| UNC["UNUserNotificationCenter"]
  ReminderAlerts --> ReminderPlanner
  SetupView -->|alertStatus, refreshAlertStatus| Store
  SetupView -->|openSystemSettings| ReminderAlerts
```
