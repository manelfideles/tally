# 0009 — Past days count as complete

- Status: accepted
- Date: 2026-12-02
- Ticket: TALLY-25

## Context
ADR 0005 put the progress rules in `Challenge`. One of them was `openDays`: the past days that are not complete. An open day did not count in "days down". It also ended the streak. The left pane showed an orange "N days to finish logging" link. The grid drew an open day with a dashed orange edge.

For a person with an injury or a bad day, this nagged them for a goal they could not meet. The app should not punish a miss.

## Decision
- **One rule.** `Challenge.isCounted(day)` is `day < today || isComplete(day)`. Every past day counts. Today counts only once it is complete.
- **Progress.** `completedDays`, `streak` and `roughDays` use `isCounted`. The streak counts back from today when today is complete, and from yesterday when it is not. A miss never breaks it.
- **Unchanged.** `isComplete` still means every habit is done. The celebration and the progress bar use it. `daysToGo` is unchanged. A past day stays editable.
- **Removed.** `openDays` is deleted from `Challenge` and `Store`. The "N days to finish logging" link is gone.
- **Grid.** A past day that is not complete is a solid square at 0.55 opacity, in the mood colour. It has no dashed edge. Today stays an outline until it is complete.
- **Day panel.** A partial past day says "Past day, counted. You can still edit it." in muted text. A complete one still says "Past day, fully logged."
- **No data change.** `data.json` is the same. The rule reads the same logs.

## Consequences
- The streak now equals "days down" while the challenge runs. A "day streak" number adds little. A later ticket may remove it.
- A past day with no log at all also counts. The rule for days with no logs is out of scope here.
- There is no "skipped on purpose" toggle. Every miss counts the same way.
- ADR 0005 still lists `openDays`. It is not rewritten. This record supersedes that one rule.

## Alternatives considered
- Keep `openDays` and add a "skip this day" toggle — more UI and a new field in `data.json`, and the person still has to mark each miss.
- Count a past day only when it has some log — a day of rest with no log would still break the streak.
- Hide the link but keep the old streak rule — the streak would still break, and the grid would not match the numbers.
