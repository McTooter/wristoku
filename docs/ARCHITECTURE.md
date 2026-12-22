# Architecture

## Principles

- **Offline first.** SQLite is the source of truth; sources, trackers and sync are optional
  network layers that fill or push it.
- **Watch-sized.** No heavy dependencies, no WebView, no WASM. Decode images at display size,
  keep caches small on low-memory hardware.
- **Newest wins.** Reading progress and every synced record carry a timestamp; older data can
  never overwrite newer data.
- **WatchOS 8 safe.** APIs newer than watchOS 8 are behind `#available` (see `Platform`).
- **Real watchOS background model.** Apple's `BackgroundTasks` framework does not exist on
  watchOS; the app uses WatchKit's `WKApplicationRefreshBackgroundTask` and reschedules itself
  after every wake-up.

## Modules

| Module | File(s) | Responsibility |
|---|---|---|
| App shell | `App/AidokuWatchApp`, `RootView`, `AppDelegate`, `AppEnvironment` | SwiftUI lifecycle, six-section TabView, background tasks, one-time bootstrap |
| SettingsManager | `Settings/SettingsManager`, `SettingsModels` | Persisted `AppSettings`, change timestamps |
| MangaRepository | `Repositories/MangaRepository` | Manga/chapter/library/progress SQL |
| ChapterManager | `Repositories/ChapterManager` | Source fetch → store, next/prev, unread counts |
| MangaLibraryManager | `Repositories/MangaLibraryManager` | Observable library facade for SwiftUI |
| ReadingHistoryManager | `Repositories/ReadingHistoryManager` | History rows, sessions, statistics |
| CategoryManager | `Repositories/CategoryManager` | Categories and memberships |
| UpdateManager | `Repositories/UpdateManager` | New-chapter feed |
| SourceManager | `Sources/SourceManager` | Configured sources, adapter construction |
| Sources | `Sources/*` | `MangaSource` protocol; Local, Komga, Kavita, Suwayomi, OPDS |
| Archive | `Archive/*` | DEFLATE inflater, ZIP reader, EPUB, ComicInfo |
| ImageCacheManager | `Images/ImageCacheManager` | Memory + disk cache, downsampling, archive reads |
| MangaReader | `Reader/*` | Reading session state machine and UI |
| DownloadManager / Store | `Downloads/*` | Queue, pause/resume, manifests, storage checks |
| TrackerManager | `Trackers/*` | Links in SQLite, 4 service clients |
| SyncManager | `Sync/*` | WatchConnectivity, merge rules, Aidoku backup import/export |
| NotificationManager | `Notifications/*` | Local notifications, background refresh scheduling |

## Data model (SQLite)

Schema version 1 (`Storage/Schema.swift`):

- `manga` - one row per `sourceKey|mangaKey`, metadata and cached cover path.
- `chapters` - per manga, unique `(manga_id, chapter_key)`.
- `library` - manga in the user's library, date added, last opened, favorite.
- `manga_progress` / `chapter_progress` - `updated_at` timestamps used for conflict resolution.
- `categories`, `manga_categories`.
- `history` - one row per manga/chapter with the newest page.
- `reading_sessions` - start, end, pages read (statistics).
- `tracks` - per manga + tracker link and remote status.
- `downloads` - persisted queue/state, mirrored by `DownloadStore` manifests on disk.
- `updates` - new-chapter feed with a seen flag.
- `sources` - configured source records (passwords live in Keychain).
- `sync_meta` - reserved for sync bookkeeping.

Identity is always `MangaIdentity.make(sourceKey:mangaKey:)` = `"source|key"`. Chapter identity is
`"mangaID|chapterKey"`. This mirrors Aidoku's identity-based relations without Core Data.

## Threading

- **Database:** one serial queue (`WatchDatabase`). Re-entrant, so migrations can run inside the
  open call. Reads are synchronous but small; downloads and imports use the same queue.
- **Network:** `URLSession` completion handlers, always hopping to the main queue before touching
  UI state.
- **Files/decoding:** dedicated serial/concurrent queues (`fileQueue`, `decodeQueue`,
  `archiveQueue`) so ZIP inflation and JPEG decoding never run on the main thread.
- **UI state:** `ObservableObject`/`@Published` updated on the main queue.

## Reader design

`MangaReaderModel` is a small state machine:

1. `loadPages()` prefers a downloaded manifest, otherwise asks the source.
2. Restores the page from chapter progress, then manga progress.
3. `ReaderPagedView` shows one page with tap zones/swipes; `ReaderWebtoonView` shows a
   `LazyVStack` and tracks the visible page.
4. Every page change saves progress (throttled to twice per second), history, sync queue and -
   when a chapter completes - tracker push.
5. Chapter transitions reuse the same view and reset the session.

`ReaderPageView` handles image/text rendering, double-tap zoom, pinch zoom, panning and
gesture routing. Images are decoded through `ImageCacheManager` at the screen's pixel size.

## Downloads

`DownloadManager` keeps a serialized queue of jobs on the main queue and performs page work
off-main:

- Resolves pages from the source.
- For each page: fetch/extract/copy → optional downsample by quality setting → write to
  `Downloads/<hash>/<hash>/page-NNN.bin`.
- Persists progress every few pages and on state changes; a manifest is written on completion.
- Resume continues at the first missing page; pause cancels the in-flight request.
- Before each page it checks free space against the user reserve.

The reader reads the manifest and serves `file:` page resources, so downloaded chapters work
with airplane mode on and the source removed.

## Sync and backup

`SyncManager` is the watch end of a versioned JSON protocol over WatchConnectivity
(application context for progress, user info for snapshots, file transfer for backups). Merge
functions compare timestamps per record. `AidokuBackup` imports the original Aidoku `.aib`
(ZIP/JSON) tolerantly and exports the watch data as versioned JSON. See
[SYNC_PROTOCOL.md](SYNC_PROTOCOL.md).

## Memory and performance choices

- `ImageIO` thumbnail decoding with `kCGImageSourceThumbnailMaxPixelSize`.
- `NSCache` cost limit 20 MB on low-memory watches, 48 MB otherwise.
- Disk page cache trimmed on launch and after writes.
- `LazyVStack`/`List` instead of eager stacks for long chapter and page collections.
- One concurrent download and one prefetched page on Series 3.
- No timers in the reader unless auto-advance is enabled.
- WAL SQLite with `synchronous=NORMAL`.
- `autoreleasepool` around image decoding.

## Dependencies

None. Apple SDK only: SwiftUI, WatchKit, WatchConnectivity, Foundation, SQLite3, ImageIO,
UIKit (watch subset), Security, UserNotifications, Combine.
