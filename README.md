# Hard75 — 75-day habit tracker for the macOS menu bar

```bash
make run          # launch in the menu bar (click the flame at the top right)
make snapshots    # render the popover to snapshots/*.png (light, dark, celebration, past day, setup)
```

Needs macOS 14+ and Swift 5.10+ (Command Line Tools are enough). Design history: NOTES.md.

Layout: `Sources/Hard75/` — `Store.swift` (model), `Theme.swift`, `Views/` (tracker, setup, components), `Dev/` (snapshot tool).
