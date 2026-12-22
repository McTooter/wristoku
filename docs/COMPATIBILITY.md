# Compatibility checklist

Status legend:

- **Done** - implemented and functional on the watch.
- **Partial** - implemented with documented limits.
- **iPhone** - requires a paired iPhone / companion app.
- **watchOS** - not possible on watchOS (explained).

## Devices and system

| Requirement | Status | Notes |
|---|---|---|
| Series 3, watchOS 8.8.1 | Done | Deployment target 8.0. Code avoids watchOS 9+ APIs except behind `#available`. Low-memory tuning (20 MB image cache, one download, one prefetched page). |
| Series 4+, watchOS 9+ | Done | Same binary; newer APIs are enabled automatically. |
| Separate compatibility paths | Done | `Platform.isWatchOS9OrLater`, `isLowMemoryDevice`, plus runtime `#available` checks. |
| 32-bit / low RAM / battery care | Done | Downsampled decoding, no animations by default, no background timers in the reader, WAL SQLite, lazy stacks. |

## A. Manga library

| Feature | Status | Notes |
|---|---|---|
| Display library | Done | `LibraryView` + `MangaLibraryManager`. |
| Cover images | Done | Two-level cache; covers persisted in Application Support. |
| Titles and descriptions | Done | Detail screen shows summary, author/artist, genres, status. |
| Reading progress | Done | Per chapter and per manga, persisted in SQLite. |
| Unread chapter indicators | Done | Counts and progress bars. |
| Recently updated | Done | "Last Updated" sort and Home updates feed. |
| Continue reading | Done | Home section backed by newest progress. |
| Favorites | Done | Heart, context menu, library filter data. |
| Search in library | Done | Text field filters title/author. |
| Sort and filter | Done | Title/added/opened/updated/unread; all/unread/started/completed; category; ascending. |
| Metadata (author, artist, genres, status) | Done | Stored from sources/backups. |

## B. Manga discovery

| Feature | Status | Notes |
|---|---|---|
| Browse installed sources | Done | Local, Komga, Kavita, Suwayomi, OPDS. |
| OPDS catalogs | Done | `OPDSSource`: any OPDS 1.x feed (Calibre content server, Komga `/opds/v1.2`, Kavita `/api/opds`, COPS). Navigation entries browse sub-catalogs, acquisition entries read as CBZ/EPUB/images, OpenSearch is used for search when the catalog advertises it. |
| Popular / latest lists | Done | Depends on source support (`supportsPopular/Latest`). |
| Search by title | Done | Source search where supported; local Suwayomi filters its library. |
| Manga details + cover | Done | Remote cover downloaded with the source's auth and cached. |
| Chapter list | Done | Stored locally; refresh from source. |
| Source-specific content | Partial | Only HTTP API sources can run on the watch. Aidoku WASM `.aix` sources need the iPhone (see below). |

## C. Manga reader

| Feature | Status | Notes |
|---|---|---|
| Full-screen page display | Done | Black background, page fills the screen. |
| Vertical scrolling | Done | Webtoon/text layout with `LazyVStack`. |
| Horizontal page navigation | Done | Paged layout: swipe + left/right tap zones, RTL-aware. |
| Previous/next chapter | Done | Reader controls and end-of-chapter screen. |
| Page counter / chapter info | Done | Overlay controls (page counter can be hidden in settings). |
| Double-tap zoom | Done | Configurable, with pinch zoom and pan on paged layout. |
| Image scaling | Done | Fit Screen, Fit Width, Fill. |
| Image caching | Done | Memory `NSCache` + disk cache with LRU trimming. |
| Loading indicators | Done | Per page and per chapter. |
| Error recovery | Done | Error message + Retry; downloads retry with backoff. |
| Automatic progress sync | Done | Local always; iPhone via WatchConnectivity when a companion exists. |
| Resume from last page | Done | Chapter progress, then manga progress. |
| Different layouts | Done | Paged, vertical/webtoon, text pages for EPUB. |
| Configurable controls/gestures | Done | Tap-zone inversion, page animation, haptics, auto-advance speed. |

## D. Downloads

| Feature | Status | Notes |
|---|---|---|
| Download chapters | Done | Any source page shape (remote/file/archive/text). |
| View downloaded chapters | Done | Downloads tab + per-chapter indicators. |
| Offline reading | Done | Reader prefers downloaded manifests. |
| Progress | Done | Per page, persisted and displayed. |
| Queue | Done | Serialized queue, one or two active jobs. |
| Pause / resume | Done | Cancels the active request, keeps finished pages, resumes at the first missing page. |
| Delete downloads | Done | Per chapter or all. |
| Automatic cleanup | Done | Optional read-chapter cleanup at launch + delete-after-reading. |
| Storage-aware | Done | Refuses to continue below the configured reserve; shows the reason. |

## E. Reading history

| Feature | Status | Notes |
|---|---|---|
| Recently read manga | Done | Home + History. |
| Previously opened chapters | Done | One row per manga/chapter, newest first. |
| Last read page | Done | Shown and resumable. |
| Reading progress | Done | Per chapter and manga. |
| Reading statistics | Done | Manga, chapters, pages, time and sessions. |
| Continue from last position | Done | Home and History links. |
| Sync history with iPhone | Partial | Record-level sync is implemented on the watch side; the iPhone app has no watch companion, so it requires the companion described in `SYNC_PROTOCOL.md` (or a backup import). |

## F. Categories and filters

| Feature | Status | Notes |
|---|---|---|
| Manga categories | Done | Per-manga assignment sheet. |
| Add/remove categories | Done | Create in the sheet; delete via context menu. |
| Assign manga to categories | Done | Checkbox list. |
| Category filtering | Done | Library filter sheet. |
| Unread filtering | Done | |
| Started / completed filtering | Done | |
| Sorting | Done | Five sort keys, ascending/descending. |
| Search filters | Done | Library text search + source search. |

## G. Trackers

| Feature | Status | Notes |
|---|---|---|
| Tracker architecture | Done | `TrackerService` protocol + `TrackerManager` + links in SQLite. |
| AniList | Done | GraphQL search + list entry update; user token. |
| MyAnimeList | Done | v2 search + list-status PATCH; user token. |
| Bangumi | Done | Subject search + collection update; user token. |
| Shikimori | Done | Manga search + user-rate create/update; user token. |
| Reading/completed/planning/paused/dropped statuses | Done | Mapped per service. |
| Tracker sync | Done | Pushed when a chapter completes and from the tracker screen. |
| Manual progress updates | Done | Status, chapter and score controls. |

Limits: logging in uses a pasted access token (no OAuth browser flow on a watch), and the
services' APIs may change - errors are shown verbatim.

## H. Updates and notifications

| Feature | Status | Notes |
|---|---|---|
| New chapter notifications | Done | When a library refresh discovers chapters. |
| Manga update indicators | Done | Home updates list with unread dot; mark-all-seen. |
| Library refresh | Done | Manual button; background refresh when watchOS grants it. |
| Reading reminders | Done | Daily calendar notification at a chosen hour. |
| Download completion notifications | Done | Local notification on finish. |

Background refresh is **Partial**: watchOS decides when (and whether) the app is woken.
The app reschedules the next attempt each time.

## I. Settings

| Group | Status | Notes |
|---|---|---|
| Appearance | Done | System/Dark/Light applies to the app. |
| Reading direction | Done | LTR/RTL affects paging and tap zones. |
| Reading layout | Done | Paged / Vertical / Text. |
| Image scaling | Done | Fit screen / fit width / fill. |
| Auto-scroll | Done | Timer-driven page advance with adjustable speed (vertical scrolls to the page). |
| Reader controls | Done | Tap zones, page animation, page number, haptics. |
| Haptic feedback | Done | Tap, page turn, success/failure. |
| Download preferences | Done | Quality, concurrency, cleanup, delete-after-read, reserve. |
| Synchronization preferences | Done | Sync toggle, snapshot send, backup import/export. |
| Storage management | Done | Usage breakdown, cache trim/clear, delete downloads, backups. |

## J. Backup and synchronization

| Feature | Status | Notes |
|---|---|---|
| WatchConnectivity sync | Done (watch side) | `SyncManager` implements context, user-info and file transfer with merge rules. |
| Sync with the original Aidoku iPhone app | Partial | The original app has no watch companion and cannot be modified from the IPA. Importing its `.aib` backup works today; live two-way sync needs a companion implementing the protocol. |
| Library sync | Done | Library entries/categories merge on receive. |
| Manga metadata sync | Done | Manga rows are part of `.aib` import; the sync envelope carries progress/tracks. |
| Reading history sync | Done | Newest-wins per history row. |
| Reading progress sync | Done | Timestamped, never overwritten by older data. |
| Categories sync | Done | Via library entries and `.aib`. |
| Favorites sync | Done | Via library entries. |
| Download information sync | Partial | The watch keeps download manifests locally; transferring page files needs a companion file transfer. |
| Tracker status sync | Done | Track records with timestamps. |
| Reader preferences sync | Done | Settings envelope with an `updatedAt` guard. |
| Offline-first | Done | Everything is local SQLite; network is optional. |
| Never overwrite newer progress | Done | Both the repository and sync layer compare `updated_at`. |

## Interface

| Requirement | Status | Notes |
|---|---|---|
| Native SwiftUI watch UI | Done | No iPhone layout reused. |
| Compact navigation | Done | Six-page TabView, each with its own NavigationView. |
| Scrollable manga lists | Done | |
| Readable typography | Done | Watch-sized fonts and one-line truncation. |
| Circular controls | Done | `CircleIconButton` in reader and detail screens. |
| Dark mode | Done | Default watch appearance plus a theme setting. |
| Haptic feedback | Done | |
| Efficient image loading | Done | Downsampled, cached, cancellable. |
| Minimal animations | Done | A 0.12 s page crossfade at most, off by default. |
| Loading and error states | Done | Every network screen has both, with retry. |
| Main navigation (6 sections) | Done | Home, Library, Browse, Downloads, History, Settings. |
| Home content | Done | Continue reading, updates, recently read, shortcuts. |

## Not supported on the watch (with the reason)

| Aidoku feature | Why | Watch alternative |
|---|---|---|
| Running Aidoku WASM (`.aix`) sources | Wasm3 + source ABI + HTML/JSON host is too heavy and fragile on a Series 3, and the ABI cannot be reproduced from the IPA | Use HTTP sources on the watch, or browse/queue on the iPhone |
| OCR dictionary popup / vocabulary | No camera, no room for an OCR overlay; the original uses UIKit popovers | None (text reader stays available) |
| Double-page spreads | Screen too small | Single page |
| Background URLSession downloads | Not available on watchOS | Foreground queue with pause/resume |
| Continuous pixel-perfect auto-scroll | `ScrollView` on watchOS 8 cannot be offset precisely; only anchor scrolling | Page auto-advance with anchor scrolling |
| Full OAuth browser login for trackers | Token entry is the only reliable flow on the watch | Paste an access token |
| iPhone-side UI | Out of scope for this deliverable | Companion protocol documented |

## Original app analysis summary

The IPA (Aidoku 0.9.1, iOS 15+, arm64) has no watch bundle. It uses Core Data with
`MangaObject`, `ChapterObject`, `SourceObject`, `CategoryObject`, `TrackObject`, `HistoryObject`,
`LibraryMangaObject`, `MangaUpdateObject`, `LocalFileInfoObject`, `ReadingSessionObject`,
WASM sources via Wasm3, and AniList/MyAnimeList/Bangumi/Shikimori trackers. Details and the list
of what cannot be recovered from a compiled IPA are in [AIDOKU_ANALYSIS.md](AIDOKU_ANALYSIS.md).
