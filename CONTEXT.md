# Tally — domain language

Words the code and the docs use. Architecture words (module, interface, seam, adapter, depth) follow the glossary in the architecture-review skill.

- **Challenge** — one run of 75 days. Tally keeps one at a time. Starting over or switching program deletes its logs and photos and starts day 1 today.
- **Day** — a number from 1 to 75. **Today** is derived from the start date and the clock, and never goes above 75.
- **Habit** — the definition of something to do: a title, a kind (check, counter or photo), a goal, a step and a unit. What you logged is not part of it.
- **Preset** — the program: *75 Hard* (fixed habits) or *Custom* (editable habits).
- **Day log** — everything logged on one calendar day, plus a copy of the habits that applied that day. Editing or deleting a habit later never changes a past day.
- **Complete day** — every habit of that day is done. A counter is done at its goal; a photo habit is done when it has a photo.
- **Counted day** — a day that counts toward "days down" and the streak. Every past day counts, complete or not, so a missed goal never breaks the streak. Today counts only once it is complete. A past day stays open to edit.
- **Streak** — the number of consecutive counted days up to today (or up to yesterday while today is still open).
- **Rough day** — a counted day with a mood of 2 or lower. "Rough days, still done."
- **Reminder** — a time of day and a label. The **reminder plan** is the list of alerts for today and the next six days.
- **Progress photo** — the photo habit's log: a JPEG file, long edge at most 2048 px.
- **Camera timer** — Off, 3, 5 or 10 seconds before the camera takes the photo. Default 3 s.
- **Bundled / unbundled** — running the installed `Tally.app` (bundled) or `make run` (unbundled). Native macOS features (notifications, camera, open at login) only work bundled, and must stay off safely when unbundled.
- **Popover** — the window that hangs from the menu bar icon. **Setup** is its second screen.
- **Clock** — where a Challenge gets "now". The app passes the real one; a test passes a fixed one.
- **Capture source** — what the camera card takes pictures from: the real webcam, or a fake in tests.
