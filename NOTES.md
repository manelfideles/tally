# 75 Hard menu bar tracker — design prototype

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

## Verdict

_TBD. Record which variant won (or which parts to combine) and why. Then delete `Sources/Hard75/Prototype/` and rebuild the winner properly._
