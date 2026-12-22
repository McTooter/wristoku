# Testing

## What was verified while building this project

- The supplied IPA was unpacked and analyzed (see [AIDOKU_ANALYSIS.md](AIDOKU_ANALYSIS.md)).
- All 81 Swift sources parse cleanly with the tree-sitter Swift grammar
  (`Tools/check_swift_syntax.py`); the grammar's known empty-tuple `()` limitation is filtered
  explicitly and any other error fails the check.
- The DEFLATE algorithm used by `Archive/Inflater.swift` was mirrored line-by-line in Python and
  validated against 63 streams: zlib levels 0-9 and real compressed ZIP entries
  (`Tools/validate_inflate.py`, which also accepts an IPA/ZIP path and otherwise builds one).
- Regenerating the Xcode project from the file tree produces no diff
  (`Tools/generate_xcodeproj.py`).
- GitHub Actions (`.github/workflows/build.yml`) runs the three checks above plus a real
  `xcodebuild` watchOS simulator build on a macOS runner.
- The generated `project.pbxproj`, scheme, workspace, `Info.plist` and asset catalog JSON were
  validated structurally.
- APIs newer than watchOS 8 were audited and either removed or placed behind `#available`.

## What could NOT be verified in this environment

This repository was produced on Windows. Xcode, the watchOS SDK and Apple Watch hardware are
not available here, so the app has **not been compiled or run** as part of this delivery.
The checklist below is the test plan to execute on a Mac before calling a build release-ready.

## Test matrix

| Device | OS | Purpose |
|---|---|---|
| Apple Watch Series 3 (38/42 mm) | watchOS 8.8.1 | Lowest memory, 32-bit ABI, old SwiftUI behavior |
| Apple Watch Series 4+ | watchOS 9 (and newest supported) | Modern path, all features |
| Apple Watch simulator | watchOS 8 if available in your Xcode, plus newest | Fast iteration |

For each device, test both with the paired iPhone available and in airplane mode.

## Core test cases

### 1. Launch and persistence
1. Fresh install → app opens on Home without crashes.
2. Add a library entry, read a few pages, force-quit, relaunch.
3. **Expect:** library entry, last page and history are restored.

### 2. Library
1. Import a CBZ (Browse → Import Files or URL).
2. Open it from Browse, add to library.
3. Verify cover, title, unread count, progress bar.
4. Search, sort by each key, filter unread/started/completed and by category.
5. **Expect:** lists update immediately; no "all read" when chapters are unread.

### 3. Source browsing
1. Local Files: popular/latest/search.
2. Komga: configure URL + credentials, browse, search, open a series.
3. Kavita / Suwayomi: same, watching for version-specific errors.
4. Invalid credentials → clear error, retry available.
5. **Expect:** covers load or show a placeholder; no fake rows.

### 4. Reader
1. Open a chapter from library, browse, history and downloads.
2. Turn pages with swipe and left/right zones in LTR and RTL.
3. Double-tap zoom, pinch, pan; verify page turn is disabled while zoomed.
4. Change image scaling, layout (paged/vertical), direction; recheck.
5. Read to the last page → end screen → Next Chapter.
6. Navigate previous/next chapter; page counter follows.
7. Kill the app mid-chapter → reopen → resumes at the last page.
8. Airplane mode with a non-downloaded chapter → readable error + Retry.
9. **Series 3:** confirm smooth paging on a 100+ page chapter and no memory kill.

### 5. Downloads
1. Queue several chapters; verify progress and file sizes.
2. Pause mid-download, relaunch, resume → continues from the first missing page.
3. Fill storage (or set a huge reserve) → download stops with a storage message.
4. Read a downloaded chapter in airplane mode.
5. Delete a download → files removed (Settings → Storage reflects it).
6. Enable delete-after-reading → chapter files disappear after completion.

### 6. History and statistics
1. Read parts of several chapters.
2. History shows them newest-first with page numbers.
3. Stats increase (pages, time, sessions, chapters).
4. Clear history → lists empty; downloads remain.

### 7. Categories
1. Create categories, assign to manga, filter library by them.
2. Delete a category → membership disappears, manga remains.

### 8. Trackers
1. Enter an AniList token → search a title → link.
2. Change status/progress → Save & Sync → verify on the website.
3. Repeat for MAL, Bangumi, Shikimori (tokens from each service).
4. Invalid token → readable error, no crash.

### 9. Backup and sync
1. Export a backup; re-import it on a fresh install → library/history return.
2. Import an Aidoku `.aib` from a real iPhone backup → summary counts are plausible.
3. Import an *older* backup over newer progress → progress must NOT go backwards.
4. With a companion implementing `docs/SYNC_PROTOCOL.md`:
   - read on the watch → phone receives progress;
   - read on the phone → watch receives it;
   - simultaneously read different chapters → newest timestamp wins per record.

### 10. Network interruption recovery
1. Start a page load, disable Wi-Fi mid-request → error state; Retry works.
2. Start a download, disconnect, reconnect → retry succeeds or fails clearly.

### 11. Notifications
1. Allow notifications → read reminder scheduled at the chosen hour.
2. Download a chapter → completion banner.
3. Add a new chapter to a library source and refresh → update notification (if enabled).

## Memory and performance measurement

On a Series 3 (or simulator with the Debug Memory Graph):

1. Run with the Memory Graph / Instruments "Allocations" attached.
2. Open a 200-page chapter and page through it.
3. **Watch for:** resident memory staying bounded (image cache is 20 MB on Series 3), no growth
   per page (a leak would grow monotonically), no watchdog termination while opening a CBZ.
4. Use Xcode's Energy gauge for battery: idle reader should show almost no timer activity
   unless auto-advance is on.

## Known risk areas to test first

1. **ZIP/DEFLATE extraction** (`Archive/Inflater.swift`, `ZipArchive.swift`) with real CBZ/EPUB
   files - this is the most algorithmically sensitive code.
2. **watchOS 8 SwiftUI availability** - the project targets 8.0 but was not compiled against the
   watchOS 8 SDK; the first simulator/device build should surface anything version-specific.
3. **WatchConnectivity** - only meaningful with a companion app.
4. **Kavita/Suwayomi endpoint versions** - these servers change their APIs; errors are surfaced
   verbatim so they can be mapped quickly.
