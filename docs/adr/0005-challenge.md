# 0005 — Challenge module

- Status: accepted
- Date: 2026-11-29
- Ticket: #13

## Context
`Store` had about 45 members. It held the calendar rules, the progress rules, the log edits, the camera, the photo cache and the reminders in one place. Its interface was almost as wide as its implementation, so the module was shallow.

The calendar and progress rules read `Date.now` and `Calendar.current` inside `Store`. A test could not fix "now". So `streak`, `openDays`, `daysToGo` and `roughDays` had no test at all.

## Decision
- **One new module.** `Challenge` is a `struct` in `Sources/Tally/Challenge.swift`. It has no disk, no `NSImage`, no `ObservableObject` and no UI. It holds the rules for one run of 75 days (see CONTEXT.md: **Challenge**).
- **Fields.** `preset`, `startDate`, `customHabits` and `logs` are the four saved challenge fields. `now` and `hasPhoto` are two injected seams. `reminders` and `cameraTimer` are settings, not the challenge, so they stay in `Store`. `Challenge` is not `Codable`. `TallyData` is still the file format, so `data.json` does not change.
- **The clock.** `now` is a closure `() -> Date`. It is required in `init` and has no default. A default of `.now` would let a caller read the real clock by accident, and that is the bug this change removes. `Store.init` passes `now: { .now }`. A test passes a fixed date, or a captured `var` that it moves. `Calendar.current` is still read inside `Challenge`. Tests build their dates with the same calendar, so they pass in any time zone.
- **The photo question.** A photo habit is done only when the logged file loads. If the file is gone, the day is not complete. `Challenge` cannot load images, so it asks `hasPhoto(name)`. `Store.init` sets it to `{ [weak self] name in self?.photo(named: name) != nil }`. The photo cache and the photo join stay in `Store`. The default `{ _ in true }` lets a test without files treat a logged name as a photo.
- **One rule for "habit done".** `Habit.isDone(progress:hasPhoto:)` and `Habit.fraction(progress:hasPhoto:)` sit in `Challenge.swift`. `HabitEntry` (it holds an `NSImage`) and `Challenge` both call them. The rule has one home.
- **One published property.** `Store` holds `@Published private(set) var challenge: Challenge`. `preset`, `startDate`, `customHabits` and `logs` are now computed pass-throughs with the same names and types, with a getter and a setter. Every write goes to `challenge`, so there is one source of truth. A write sends `objectWillChange` before the value lands, like the four old `@Published` fields did. So the autosave and `ReminderAlerts` fire as before, and neither was edited. The `startDate` setter keeps the old `didSet`: it moves `selectedDay` to today. `ForEach($store.customHabits)` in `SetupView` still works through the setter.
- **Write back only on a change.** `Challenge` has mutating rules: `edit`, `toggle`, `adjust`, `setMood` and `recordTodayHabits`. `Store` runs each one on a copy, through `apply(day:_:)`, and writes the copy back only when the rule changed something. `save()` does the same with `recordTodayHabits()`, which returns `true` only on a real change. This matters. If `save()` wrote `challenge` every time, each save would send `objectWillChange`, the autosave would run `save()` again, and the loop would never end. A check guards it: a second `save()` sends no signal.
- **`LogResult`.** The log rules return `.unchanged`, `.logged` or `.completedDay`. `.unchanged` (an unknown habit id) tells `Store` to write nothing, as before. `.completedDay` tells `Store` to call `celebrate(day)`. `celebrate`, `selectedDay` and the timer are UI, so they stay in `Store`. `Store` reads `selectedDay` once per edit and passes that day to both places.
- **What stays on `Store`.** Every member the Views use keeps its name and signature. The 15 read members are now one line each and call `challenge`. `toggle`, `adjust` and `setMood` keep their signatures. `Store.edit` keeps its shape, so `setPhoto` and `clearPhoto` did not change. Camera, photos, setup, reminders and `Store.sample()` are untouched.
- **Files.** `Model.swift` is not edited. `Date.dayKey` and `DayLog` stay where they are. The two `Habit` helpers sit beside the only rule that uses them.
- **Tests.** The new `challenge` suite has 76 checks. It covers day math, completion, streak, open days, days to go, rough days, past-day copies, deleted habits, log edits, the save rule and the celebration. It uses a fixed clock and no disk, except one check that saves to a scratch folder. Eight characterization checks on `Store.sample()` were written first and run on the old `Store`. They passed with the numbers worked out by hand. The store, reminders, camera and login suites did not change.

## Before / after

Before. `Store` holds the rules and reads the system clock inside itself. A test can reach the rules only through `Store`, with the real clock.

```mermaid
flowchart LR
  Views["Views and App"] -->|"about 45 members"| StoreBox
  StoreBox -->|"Date.now and Calendar.current"| Clock["system clock"]
  StoreBox -->|"load, save, photos"| Storage
  Alerts["ReminderAlerts"] -->|"observes changes"| StoreBox
  OldTests["store and reminders suites"] -->|"real clock only"| StoreBox
  subgraph StoreBox["Store: one module for everything"]
    Rules["calendar and progress rules"]
    Logging["log edits and celebrate"]
    Rest["UI state, setup, camera, reminders, photo cache"]
  end
```

After. `Challenge` holds the rules and gets "now" and the photo question through two closures. `Store` keeps the same members and delegates.

```mermaid
flowchart LR
  Views["Views and App"] -->|"same members, same names"| StoreBox
  StoreBox -->|"reads, log edits, save rule"| Challenge
  StoreBox -->|"now: { .now }"| Clock["real clock"]
  Challenge -->|"hasPhoto(name)"| PhotoCache["Store photo cache"]
  StoreBox -->|"load, save, photos"| Storage
  Alerts["ReminderAlerts"] -->|"observes changes"| StoreBox
  ChallengeTests["challenge suite"] -->|"fixed clock, no disk"| Challenge
  ChallengeTests -->|"sample data, wiring checks"| StoreBox
  subgraph StoreBox["Store: UI state, setup, camera, reminders, photo join"]
    Published["@Published challenge and pass-throughs"]
    PhotoCache
  end
```

What was wrong: `Store` put the calendar rules, the progress rules, the log edits, the camera, the photos and the reminders in one module. Its interface was almost as wide as its implementation (shallow). The rules read the system clock inside it, so there was no seam to fix "now". Four rules had no test, and the rules had low locality.

How this solves it: `Challenge` is a deep module. A small interface hides all the rules: saved state, an injected clock and one photo question. A test crosses the same seam with a fixed clock, so every rule now has a test. `Store` keeps its public members and delegates, so the Views did not change.

## Consequences
- **New term for CONTEXT.md (proposed, not added here):** **Clock** — the source of "now" that a `Challenge` reads. The real one is `{ .now }`. A test passes a fixed one.
- `Store` still has the delegating members, one line each. The Views did not change. The depth gain is in `Challenge`, not in a smaller `Store` interface.
- Ticket #14 (persistence) must re-point one line: `challenge.hasPhoto = { ... photo(named:) ... }` in `Store.init`. Nothing else in `Challenge` knows about photos.
- `Calendar.current` is still read inside `Challenge`. A test that must control the time zone cannot do it yet. A later ticket can add a calendar parameter if a second adapter appears.
- A write to a pass-through sends the whole `challenge` again. That copies one dictionary and a few arrays. The cost is small.
- A new mutating rule on `Challenge` must be called on a copy, and written back only on a change. Calling it on `store.challenge` every time brings back the autosave loop.
- The rule "a photo habit needs a loadable file" is now pinned by a check (`hasPhoto` false keeps the day open). Any later change to photo storage must keep it.

## Alternatives considered
- A `now` parameter on every rule, like `reminderPlan(now:)` — the Views call `store.streak` with no argument, and about ten rules would need the parameter.
- A `Clock` protocol — there is one method, so a closure is enough.
- Keep four `@Published` fields and build a `Challenge` on each read — two copies of the state, and a struct rebuilt for every read.
- `Challenge` as an `ObservableObject` class — a second publisher to bridge to the autosave and `ReminderAlerts`, and no value semantics for the tests.
- Store photo presence in `DayLog` — this changes the `data.json` format.
- Inject `Calendar` too — one adapter only, so a hypothetical seam.
