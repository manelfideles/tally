# Tally — design notes

_The app started as "Hard75" and was renamed Tally on 2026-11-29._

**Question:** What should the menu bar popover look like?
It must show a simple daily to-do list, today's progress, and total 75-day progress.

**Plan:** Three structurally different variants live in one SwiftUI `MenuBarExtra`.
A yellow switcher bar (DEBUG builds only) and the ←/→ keys cycle between them.
All state is in memory. It resets on every launch.

| Key | Name | Hero element | Task interaction | Menu bar label |
|-----|------|--------------|------------------|----------------|
| A | Checklist | Two thin progress bars | Checkbox + −/+ steppers | `☑ 2/6` |
| B | Rings | Concentric rings (today inside, 75 days outside) | Tap-to-fill tiles | `🔥 50%` |
| C | 75-Dot Journal | 75 dots (Pinterest printable look) | Square checkboxes, droplets, page pill, daily note | `23/75 · 2/6` |

## Inputs

- Pinterest 75 Hard trackers: 75-circle printable grids, beige/vintage and pink/red palettes, minimal checklists.
- App Store 75 Hard apps: water counter (gallon = 8 × 16 oz), page counter, streaks, progress photos, reminders, daily notes, "miss = restart".
- App Store menu bar to-do apps (TodoBarPro, ToDoBar, Check Check Check): count in the menu bar, reminders, streaks, minimal popover.

## Round 1 verdict (A/B/C, deleted — see git history)

- **A Checklist — keep:** checked/unchecked list, −/+ for cumulative numbers, start + finish dates, editable reminders, day streak.
- **B Rings — keep:** dark Watch-like look, big high-contrast buttons. **Drop:** rings (hard to compare day to day), the "miss = restart" line.
- **C Journal — keep:** small progress dots + "x days down · y to go" (make the dots smaller). **Drop:** the note.

New requirements for all designs: SI units, local-only data, progress photo from webcam or upload,
presets (75 Hard fixed / Custom editable habits), celebration when the day is complete,
light + dark following the system, mood on a smiley scale.

## Round 2 — D/E/F

| Key | Name | Structure |
|-----|------|-----------|
| D | Stack | One column. Watch-black rows in vivid colours; done rows fill solid. Slim 25×3 dot strip. Setup behind a button. |
| E | Tabs | Today (big 2-column tiles, segmented today bar) · Journey (75 dots tinted by mood, stats) · Setup. |
| F | Two-pane | Wide popover. Left: streak, 10-column dots, dates, reminders. Right: A-style checklist + mood track. |

Prototype stubs: data is in memory; the webcam button inserts a placeholder (upload is real).

## Round 2 verdict (D/E/F, deleted — see git history)

- **All:** Setup must show everything with no scrolling; bigger, easier controls that match each design. No habit icons. Presets in a dropdown (room for more presets).
- **D — keep:** everything in one view. **Drop:** neon look (too childish).
- **E — keep:** dots coloured by mood ("hard things even when you're not in the mood"); each item fills with today's progress. **Drop:** tabs (too many clicks); big orange "done" tiles read as toggles.
- **F — winner layout:** overall progress and today side by side.

## Round 3 — G/H/I (all two-pane, from F)

| Key | Name | Look | Row progress | Left pane | Mood |
|-----|------|------|--------------|-----------|------|
| G | Graphite | Neutral stone/graphite, calm green | Row background fills | Streak, mood dots, down/to go, "rough days still done", dates, reminders | Faces at the bottom |
| H | Paper | Warm, serif, earthy | Hairline under each row fills | Big "days down", mood dots + legend, streak, dates | Asked first, at the top |
| I | Mono | Black/white SF Rounded, colour only for mood | Card fills; done = solid check badge | Square mood heatmap + 2×2 stat tiles, next reminder | Faces in a capsule track |

Setup (shared, themed): two panes with no scrolling. Program dropdown, start date ±1 day, reminders ±15 min + label,
habits with type dropdown, goal ±step, unit dropdown (SI), step dropdown.

## Verdict — G "Graphite" won (round 3)

Folded into the app on 2026-11-29. Prototype variants, switcher and round-specific code deleted (see git history).
Final tweaks applied with the winner:

- Day grid uses squircles (from I).
- **No reset on a miss.** Each day has its own log. Every past day counts, even with a missed goal (see ADR 0009).
  A past day with something not logged is a faint solid square. Tap a square, use ‹ ›, or press ←/→ to open any past day and edit it.
  The streak counts every past day, so a miss never breaks it. (Before TALLY-25, such a day stayed "open" with a dashed orange edge.)
- Colours more vivid (accent, mood scale, flame), with the accent used in the same places as before.

## Persistence decisions (2026-11-29)

- Local JSON (`data.json` + `data.backup.json`) and JPEG photos in `~/Library/Application Support/Tally/`. No database, no network.
- One challenge at a time. Switching program or "Start over" asks for confirmation, then clears logs and photos and starts day 1 today.
- Photos compressed: long edge ≤ 2048 px, JPEG quality 0.8.
- No export for now.
- Logs keyed by calendar date. Each day stores a copy of its habits, so editing or deleting a habit never changes past days.

## Viewing a saved photo (2026-12-02)

- Three looks were compared: a full lightbox, a centred card, and a filmstrip. **Filmstrip won.** The viewer replaces only the right pane. The day grid stays visible. A strip of 3 neighbours on each side sits under the photo. The strip is a fixed window, not a `ScrollView`, because a `ScrollView` does not draw in `ImageRenderer` stills.
- The view is UI state only (`Store.viewedPhoto`). It never touches `data.json` or the photo files. While it is open, `select(_:)` is blocked, as it is for the camera. `stepPhoto` is the one place that changes the day on purpose.
- The view closes when the popover hides, when Setup opens, and when its photo goes away (cleared, habit removed, start over). It is read-only: no delete or replace.
