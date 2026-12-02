<p align="center">
  <img src="assets/logo.svg" alt="Tally" width="300">
</p>

<p align="center"><b>A 75-day habit tracker that lives in your Mac's menu bar.</b><br>
Run the 75 Hard challenge, or build your own set of habits. Everything stays on your Mac.</p>

<p align="center">
  <img src="docs/screenshots/today.png" alt="Tally in light and dark mode" width="900">
</p>

## What it does

- **Lives in the menu bar.** Click the tally icon to see the whole challenge and today side by side. The icon shows today's progress (`2/6`) and your streak.
- **Two programs.** *75 Hard challenge* uses the official rules. *Custom* lets you add, rename, and remove habits. A habit is a checkbox, a counter (for example 8 km or 2 L), or a photo.
- **Rows fill up as you go.** Tap a checkbox, or use **−** / **+** on counters. Each row fills with the progress you made today.
- **75 squares, coloured by mood.** Each finished day takes the colour of the mood you logged. On the hard days you finished anyway, the colour shows it.
- **Forgot to log? Fix it later.** A missed log never resets the challenge. The day stays open until you complete it.
- **A small celebration** plays when you complete a day.
- **Progress photos** from the Mac's webcam (live, mirrored preview, like Photo Booth) or from a file.
- **Reminders that know your day.** Each reminder alerts you at its time and lists what is left ("Left today: Water, Read"). Once the day is complete, reminders stay quiet.
- **Opens at login**, if you want it to.
- **International units.** Litres, kilometres, a 24-hour clock, and day-month dates.
- **Light and dark mode.** Tally follows your system setting.

## How it works

### Today and the whole challenge

The **left pane** shows the whole challenge: your streak, the 75 day squares, the days done and the days to go, the start and finish dates, and your reminders.
The **right pane** shows one day: its habits, a progress bar, and your mood.

| Square | Meaning |
|---|---|
| Solid colour | Day complete. The colour is the mood you logged that day. |
| Faint colour with a dashed orange edge | A past day with something not logged. Click it to finish the log. |
| Outline that fills from the centre | Today, in progress. |
| Grey | A future day. |

### Fix a past day

Click any past square, use the **‹ ›** buttons, or press **← / →** to open that day. Then fix its logs.
The **"N days to finish logging"** link takes you to the first open day. Your streak counts days in a row that are fully logged, so when you fix a day, your streak comes back.

<p align="center"><img src="docs/screenshots/past-day.png" alt="Editing a past day" width="600"></p>

### Complete the day

<p align="center"><img src="docs/screenshots/celebration.png" alt="Day complete celebration" width="600"></p>

### Take the progress photo

Click the camera button on the photo habit. Tally shows a live, mirrored preview. Click **Take**, then **Use photo** or **Retake**.
Pick a timer under the preview: **Off**, **3 s**, **5 s** or **10 s**. The default is 3 s, and Tally remembers your choice. After you click **Take**, a countdown runs and the photo happens at 0.
Click **Cancel timer** (or **Cancel**, or press Esc) to stop it. No photo is saved. After **Retake**, click **Take** again to start a new countdown.
The camera turns off when you close the preview or the popover. To use a file instead, click the upload button.

<p align="center"><img src="docs/screenshots/camera.png" alt="Taking the progress photo" width="600"></p>

### View a saved photo

Click the small photo on a day to see it large. It works on today and on past days. The photo keeps its shape and is never cropped.
Press ←/→ (or click ‹ ›) to go to the previous or next photo, across days. The day on the left follows the photo. The arrows stop at the first and last photo.
Press Esc or click ✕ to close the view. While it is open, the day grid and the day keys do not change the day. The view has no delete or replace. Use ↺ on the row for that.

<p align="center"><img src="docs/screenshots/photo.png" alt="Viewing a saved photo" width="600"></p>

### Setup

Click **Setup** to choose the program, set the start date, edit habits (in *Custom*), manage reminders, and turn on **Open at login**.
All the controls are large. Everything fits on one screen, so you never need to scroll.

<p align="center"><img src="docs/screenshots/setup.png" alt="Setup" width="600"></p>

Tally runs **one challenge at a time**. If you change the program or click **Start over**, Tally asks you to confirm first. Then it clears the logs and photos and starts day 1 today.

<p align="center"><img src="docs/screenshots/new-challenge.png" alt="Confirm a new challenge" width="600"></p>

## Your data

All data stays on your Mac. Tally has no account, no cloud sync, and no network access.

```
~/Library/Application Support/Tally/
├── data.json          your challenge: program, habits, reminders, daily logs
├── data.backup.json   the previous save
└── photos/            progress photos (JPEG, max 2048 px)
```

- Logs use the calendar date as their key. If you move the start date, your logs stay on the correct days.
- Each day keeps a copy of the habits that applied on that day. If you edit or delete a habit, your past days do not change.
- Tally saves half a second after each change, and again when you quit.

Reminder alerts are scheduled with macOS for the next 7 days. Nothing leaves your Mac.

### Permissions

Tally asks for each permission when it first needs it. You can change them in System Settings.

| Permission | Why | If you say no |
|---|---|---|
| Notifications | Reminder alerts | Setup shows a hint and an **Open Settings** button |
| Camera | Progress photo from the webcam | The camera preview shows a message and **Open Settings**; uploads still work |
| Login Items | Open at login | Setup shows **Open Login Items** if macOS needs your approval |

These features need the installed app (`make install`). When you run from source (`make run`), they turn off and Setup tells you why.

## Build and run

You need macOS 14 or later and Swift 5.10 or later. The Xcode Command Line Tools are enough; you do not need the full Xcode.

```bash
make install       # build Tally.app (release, with its icon) and copy it to ~/Applications
make run           # or: run from source in debug mode
```

| Command | What it does |
|---|---|
| `make app` | Builds `build/Tally.app` |
| `make selftest` | Runs every self-test suite: the 75-day rules, save and load, photos, habit edits, start over, reminder planning and scheduling, camera flow and timer, login states, mood picker clicks, and that Setup never needs to scroll. Run one suite with `swift run Tally --selftest <area>` (`camera`, `challenge`, `login`, `mood`, `reminders`, `store`) |
| `make screenshots` | Renders the images in `docs/screenshots/` from sample data |

To keep your real data safe while you test, run with `TALLY_DATA_DIR=/some/folder make run`.

## Project layout

```
Sources/Tally/
├── Model.swift        habits, day logs, reminders, presets
├── Challenge.swift    the 75-day rules: today, streak, open days (pure, clock injected)
├── Store.swift        app state for the views; delegates the rules to Challenge
├── Persistence.swift  where data lives: the interface, plus the in-memory adapter
├── Storage.swift      the disk adapter: local JSON + photo files
├── PhotoLibrary.swift progress photos: cache, file names, compression
├── Notifications.swift  reminder planning and the scheduler (no system calls)
├── SystemNotifications.swift  the macOS notification center adapter
├── Camera.swift       camera card state: phases, self-timer countdown, mirrored crop
├── AVFoundationSource.swift  the webcam adapter
├── LoginItem.swift    open at login (SMAppService)
├── Theme.swift        the "Graphite" colours, light and dark
├── Views/             tracker, setup, shared components
└── Dev/               self-test suites (one per area) and screenshot tools
assets/                app icon and logo
docs/                  screenshots, design notes, ADRs (docs/adr/)
```

The history of the design, with three rounds of prototypes, is in [docs/design-notes.md](docs/design-notes.md).
