# Aidoku for Apple Watch

A native Apple Watch port of [Aidoku](https://aidoku.app), the manga reader. It runs on
**Apple Watch Series 3 (watchOS 8.8.1)** and **Series 4 or newer (watchOS 9+)** with a single
codebase and one watchOS 8.0 deployment target.

This is a real application, not a mockup: a SQLite library, a manga reader with paging,
webtoon and text modes, downloads with pause/resume, reading history and statistics,
categories, trackers, notifications, `.aib` backup import and WatchConnectivity sync.

> **Build environment note:** this repository was produced on Windows. It contains the full
> Xcode project and Swift sources, but the app has **not** been compiled or run here -
> Xcode only runs on macOS. Build and test instructions are in [BUILD.md](BUILD.md) and
> [docs/TESTING.md](docs/TESTING.md).

## Highlights

- **Library** - covers, unread counts, progress, continue reading, favorites, categories,
  search, sorting and filters.
- **Browse** - installed sources: local CBZ/EPUB, Komga, Kavita, Suwayomi and OPDS catalogs
  (Calibre content server, Komga `/opds`, Kavita, COPS...).
- **Reader** - full screen, paged (LTR/RTL) or vertical, previous/next chapter, page counter,
  double-tap zoom and pan, image downsampling, two-level caching, resume, retry.
- **Downloads** - queue, progress, pause/resume, storage-aware, offline reading, cleanup.
- **History & stats** - last page, pages, time read, sessions.
- **Trackers** - AniList, MyAnimeList, Bangumi and Shikimori with user-supplied tokens.
- **Sync & backup** - WatchConnectivity protocol with newest-wins conflict resolution,
  Aidoku `.aib` import, JSON export/import. Reading progress is never rolled back.
- **Watch-first UI** - compact SwiftUI, dark, haptic feedback, minimal animation.

## Compatibility

| Device | watchOS | Status |
|---|---|---|
| Apple Watch Series 3 | 8.0 - 8.8.1 | Supported (deployment target 8.0, armv7k-safe code, low-memory tuning) |
| Apple Watch Series 4+ | 9.0 and newer | Supported (all features; newer APIs behind `#available`) |

Series 3 cannot run watchOS 9 and is never assumed to. See
[docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) for the full feature checklist.

## Repository layout

```
AidokuWatch.xcodeproj/       Xcode project (single watchOS app target)
AidokuWatch/
  App/                       entry point, tab navigation, environment
  Core/                      HTTP, Keychain, haptics, platform checks, formatting
  Models/                    Manga, Chapter, LibraryEntry, progress, downloads...
  Storage/                   SQLite wrapper, schema migrations, file locations
  Repositories/              MangaRepository, ChapterManager, LibraryManager, History...
  Sources/                   source protocol + Local/Komga/Kavita/Suwayomi/OPDS adapters
  Archive/                   pure-Swift DEFLATE, ZIP/CBZ reader, EPUB, ComicInfo
  Images/                    downsampling, memory+disk cache, async cover views
  Reader/                    reader engine and paged/webtoon UI
  Downloads/                 download store and queue
  Trackers/                  4 tracker clients + manager
  Sync/                      WatchConnectivity, Aidoku backup import/export
  Settings/                  persisted settings
  Notifications/             local notifications, background refresh
  Views/                     all screens
Tools/generate_xcodeproj.py  regenerates the Xcode project from files on disk
docs/                       analysis, architecture, compatibility, sync protocol, testing
```

## Quick start

```bash
# On macOS, from the repository root:
open AidokuWatch.xcodeproj
# Select the AidokuWatch scheme, set your signing team, then Run on a paired watch.
```

Full steps: [BUILD.md](BUILD.md) and [INSTALL.md](INSTALL.md).

## Continuous integration

`.github/workflows/build.yml` runs on GitHub: a Linux job parses every Swift file with the
tree-sitter Swift grammar, validates the DEFLATE implementation and checks that the Xcode
project is in sync with the file tree; a macOS job builds the watchOS simulator target with
`xcodebuild`. Locally (any OS with Python 3): `python Tools/check_swift_syntax.py` and
`python Tools/validate_inflate.py`.

## Third-party code

No third-party packages. The project uses only Apple SDKs (SwiftUI, WatchKit,
WatchConnectivity, SQLite3, ImageIO, Security, UserNotifications, BackgroundTasks through
WatchKit).

## Credits and legal

This is an independent, unofficial watch port inspired by Aidoku. It shares no code with the
supplied IPA and is not affiliated with the Aidoku project. The original Aidoku app is
open source under GPL-3.0; if you redistribute this port, review the GPL obligations with the
upstream project. Manga sources and content are the user's responsibility.
