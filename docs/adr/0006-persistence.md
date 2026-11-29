# 0006 — Persistence seam and photo library

- Status: accepted
- Date: 2026-11-29
- Ticket: #14

## Context
`Store` held `storage: Storage?`. A `nil` value meant "keep everything in memory". Snapshots, previews and the self-test already used `nil`, so the code had two adapters (disk and memory). But the seam was hidden behind an optional. Five calls used `storage?.` and two places checked for `nil` (`storage != nil` in `init`, `guard let storage` in `save()`).

The photo code also lived in `Store`: the image cache, the file-name scheme and the call to `compressedJPEG`. So `Store.sample()` had to reach into a private cache. `TallyData` was copied field by field in `init` and in `save()`, so a new saved setting touched four places.

This ticket is a refactor. Nothing the user sees changes, and the `data.json` format does not change.

## Decision
- **`Persistence` is the seam.** It has seven members: `isDurable`, `load`, `save`, `writePhoto`, `readPhoto`, `deletePhoto`, `deleteAllPhotos`. All calls are synchronous and silent (no `throws`, no `async`). This is how `Storage` already worked, and the self-test relies on `save()` being finished when it returns. `readPhoto` returns an `NSImage?`, so the disk adapter still decodes with `NSImage(contentsOf:)`, as before. File names are plain strings: the seam only moves bytes.
- **`DiskPersistence` is the old `Storage`, renamed.** The file is still `Storage.swift`. The folder, the `TALLY_DATA_DIR` rule, the pretty-printed sorted-key JSON, the backup-then-write rule and the load fallback to the backup are unchanged. It adds `isDurable == true`.
- **`MemoryPersistence` keeps a `TallyData` value and the photo bytes in RAM.** It has no file calls at all. It is a class, so a test can give one instance to two `Store`s and so restart the app. It does not encode JSON.
- **`isDurable` gates autosave.** `init` subscribes the debounced autosave only when the adapter is durable. A memory `Store` has no autosave, as before. The adapter owns this fact, so no call site can get it wrong.
- **`save()` works on a memory `Store`.** It used to return early. Now it runs and writes into RAM. This gives the seam a testable round trip. No caller saves a memory `Store`, and autosave stays off, so nothing visible changes.
- **`PhotoLibrary` owns the photo rules.** It holds the cache, the name scheme (`<dayKey>_<first 8 characters of the habit id>.jpg`), compression and delete. Its interface is `add`, `image(named:)`, `remove`, `removeAll` and `preload`. `compressedJPEG` moved to `PhotoLibrary.swift` unchanged. `Store` keeps the UI entry points (`uploadPhoto`, the camera calls) and thin `setPhoto` and `clearPhoto` that join the library and the day log. `photo(named:)` is gone.
- **Kept on purpose.** A missing photo file is not cached, so it shows once the file appears. If compression fails, nothing is written and the original image is cached: it shows until restart, and the log still names a file. `setPhoto` still stores the photo before it edits the log, so "was the day complete" sees the old state. `preload` is the one way around the adapter. It puts an image in the cache only, so `sample()` keeps its symbol images and fake names.
- **One mapping region.** `TallyData.firstRun()` holds the first-run defaults. `init` reads `persistence.load() ?? .firstRun()` and assigns six fields. A private `snapshot` builds the `TallyData` for `save()`. A round-trip check (save, load, save gives the same bytes for a state where every field is not the default) fails if one side forgets a field.
- **The format is pinned.** The self-test saves a fixed state and checks the SHA-256 of `data.json` and `data.backup.json`, then loads the file again. The hashes were measured on the code before this change (commit `9464cf8`). A one-time check on two builds also compared the files with `cmp` and loaded each build's file in the other build (see the pull request).

## Before / after

Before:

```mermaid
flowchart LR
    Views --> Store
    Live["Store.live"] -->|"Storage()"| Store
    Samples["sample(), screenshots, suites"] -->|"storage: nil"| Store
    subgraph Store["Store"]
        Logic["app state + logging"]
        PhotoCode["photoCache, file names, compress call"]
    end
    Store -->|"storage?.load / writePhoto / readPhoto / deletePhoto / deleteAllPhotos<br/>(5 optional chains, 2 nil checks)"| Storage["Storage (struct, disk only)"]
    Store --> JPEG["compressedJPEG (free function in Storage.swift)"]
    Storage --> Disk[("data.json, data.backup.json, photos/")]
```

After:

```mermaid
flowchart LR
    Views --> Store
    Live["Store.live"] -->|"DiskPersistence()"| Store
    Samples["sample(), screenshots, suites"] -->|"MemoryPersistence()"| Store
    Store -->|"add / image(named:) / remove / removeAll / preload"| Photos["PhotoLibrary (cache, names, compressedJPEG)"]
    Store -->|"load / save / isDurable"| Seam{{"Persistence (seam)"}}
    Photos -->|"write / read / delete photo bytes"| Seam
    Seam --- Disk["DiskPersistence"]
    Seam --- Mem["MemoryPersistence"]
    Disk --> Files[("data.json, data.backup.json, photos/")]
    Mem --> Ram[("TallyData + photo bytes in RAM")]
```

What was wrong: `Store` held an optional `Storage` where `nil` meant memory. That is a seam with two adapters and no interface, so every use needed an optional chain. The photo cache, the file names and the compression also lived in `Store`, so it had poor locality, and `Store.sample()` had to reach into a private cache. `TallyData` was copied field by field in two places, so a new setting touched four.

How it is solved: `Persistence` is the seam, with `DiskPersistence` and `MemoryPersistence` as its two adapters. `PhotoLibrary` owns the cache, names and compression behind the seam, so `Store` has no optional storage and no photo code, and tests can run the photo rules in memory. The saved-field copy is one adjacent region with a round-trip test, and the on-disk bytes are pinned by a golden check.

## Consequences
- `MemoryPersistence` does not encode JSON, so only the disk check (the golden hash) guards the file format. A toolchain change to pretty-print spacing would change the hash. If that happens, regenerate the hash on a known-good commit and say so. Never edit the hash to make a run pass.
- `Store.save()` now writes into memory for a memory `Store`. No caller does this, and autosave stays off.
- Errors are still silent (`try?`). A failed write loses data without a signal. This is a follow-up, not part of this ticket.
- `PhotoLibrary` is not thread-safe, like the old `photoCache`. All use is on the main thread.
- A `Store` still lists the saved fields twice (the read block in `init` and `snapshot`). One place is not possible until `Store` holds a single saved-state value.
- Proposed `CONTEXT.md` terms: none new. These are architecture words only: `Persistence` (the seam), `PhotoLibrary`.
- The README project layout needs two new rows: `Persistence.swift` (the seam and the memory adapter) and `PhotoLibrary.swift`. The `Storage.swift` row stays true.
- ADR 0002 still reads true: `compressedJPEG` caps photos at 2048 px. It now lives in `PhotoLibrary.swift`. ADR 0004 says "`Storage.load` would fall back to the backup". The type is now `DiskPersistence`. The behaviour is the same. Old ADRs are not edited.

## Alternatives considered
- Keep `storage: Storage?` — the seam stays hidden, and every use needs an optional chain.
- `async` or `throws` on the seam — that changes behaviour, and the tests need `save()` to finish before the next line.
- `readPhoto` returning `Data?` — it moves decoding out of the adapter and could change the disk decode path.
- Keep the name `Storage` for the disk adapter — it does not read as one family with `MemoryPersistence`. It saves almost no churn, because the constructor calls change anyway.
- Fold `PhotoLibrary` into the adapters — each adapter would repeat the naming and compression rules.
- A memory adapter that encodes JSON — more code, and it would need a codec shared with the disk adapter.
- Move the field mapping into `TallyData` (`init(_ store:)`, `apply(to:)`) — the model would depend on `Store`, and it needs placeholder defaults on every `@Published` property.
