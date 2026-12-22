# Aidoku IPA Analysis

This document records what was actually recoverable from the supplied `Aidoku.ipa` and what
was **not** recoverable. It is the factual basis for the port, so nothing here is invented.

## 1. What the IPA contains

| Item | Finding |
|---|---|
| Bundle identifier | `app.aidoku.Aidoku` |
| Marketing version | 0.9.1 (`CFBundleShortVersionString`) |
| Platform | iOS / iPadOS, `MinimumOSVersion` 15.0, arm64 |
| Watch app / extensions | **None.** There is no `Watch/` bundle, no watch extension, no widget extension. |
| Embedded frameworks | Only `AsyncDisplayKit.framework` (the reader is built on ASDK collection/transition nodes). |
| Persistent store | Core Data: `Aidoku.momd`, model versions 0.1 → 0.9 plus a 0.9 ordered model (`.omo`). |
| Entitlements (from embedded provisioning profile) | iCloud key-value store + ubiquity containers, keychain access group, APNs (`aps-environment`). |
| Localizations | 40+ languages (`Localizable.strings` per language). |
| Document types / URL scheme | `aidoku://`, imports `.aix` (Aidoku source), `.aib` (Aidoku backup), `.cbz`, `.cbr`. |

The executable is a **compiled, signed ARM64 binary**. It is not a source project. Swift type
names, string literals and the Core Data model survive in it; method bodies and original
comments do not.

## 2. Recovered architecture

### 2.1 Data model (from `Aidoku.momd`)

Entity/object classes recovered from the compiled model and binary symbol tables:

- `MangaObject` – manga metadata (title, author, artist, description, genres/tags, status, cover, viewer mode, source relation, trackers).
- `ChapterObject` – chapters (volume, number, title, scanlator, language, upload date, source order).
- `SourceObject` – installed sources, their settings and source lists.
- `CategoryObject` – library categories.
- `TrackObject` – per-manga tracker links (remote id, status, last chapter read, score).
- `HistoryObject` – read chapters / last-read page.
- `LibraryMangaObject` – library entry (in-library flag, last opened, last updated chapter, categories).
- `MangaUpdateObject` – new-chapter update records.
- `LocalFileInfoObject` – locally imported files (CBZ/EPUB and similar).
- `ReadingSessionObject` – reading-session statistics (`startDate`, `endDate`, `pagesRead`).
- `UpdateObject`, `VocabObject` – app update notes and the Japanese-dictionary vocabulary list.

The relations are identity-based (`byMangaIdentity`, `byChapterIdentity` compound indexes), which
is exactly the model the watch port mirrors with string IDs of the form `sourceKey|mangaKey`.

### 2.2 Sources: WASM runtime

The binary embeds **Wasm3** plus Aidoku's WASM host layer:

`WasmAidoku`, `WasmDefaults`, `WasmGlobalStore`, `WasmHtml`, `WasmJson`, `WasmNet`,
`WasmRequestObject`, `WasmResponseObject`, `WasmStd`, `WasmImports`.

Aidoku sources are Swift sources compiled to WebAssembly and distributed as `.aix` archives.
They call a host ABI for HTTP, HTML/JSON parsing and key-value storage.

**Implication for the watch:** running Wasm3 + a source module + the HTML/JSON host on a
Series 3 (32-bit armv7k, 512 MB RAM) is not practical, and the ABI host surface is large.
The watch port therefore cannot execute Aidoku WASM sources natively. This is documented as a
limitation with an iPhone delegation path instead of being faked.

### 2.3 Trackers

Concrete clients compiled into the app: **AniList**, **MyAnimeList**, **Bangumi**,
**Shikimori** (`AniListApi`, `MyAnimeListApi`, `BangumiApi`, `ShikimoriApi` plus tracker types).
Enhanced trackers and tracker offsets exist in settings.

### 2.4 Reader

Recovered reader classes: `ReaderViewController`, `ReaderPagedViewController`,
`ReaderDoublePageViewController`, `ReaderWebtoonViewController`, `ReaderTextViewController`,
`ReaderPagedTextViewController`, webtoon/paged transition nodes, `ZoomableCollectionView(Controller)`,
reader toolbar and chapter-transition controllers. Settings strings confirm reading modes
`LTR`, `RTL`, `Vertical`, `Webtoon`, `Paged`, `Double page`, text reader paged/scroll, auto-scroll
speed/position, page transition animations, double-tap zoom disable, crop borders, downsampling,
infinite vertical scrolling and text/EPUB settings.

### 2.5 Feature surface (from strings and classes)

Library with categories, filters and unread counts; manga updates; background refresh and
new-chapter notifications; downloads with queue, pause, compression to CBZ, cancel-all and
delete-after-reading; backups (manual/automatic, `.aib`, iCloud); reading sessions/statistics;
trackers; a text/EPUB reader; a Japanese dictionary with OCR popup and vocabulary; Komga and
Kavita demo servers; Suwayomi-style external sources; saved searches; content-rating filters.

## 3. What is missing and cannot be recovered from the IPA

1. **Original Swift source code.** The IPA has no `.swift` files. Upstream Aidoku is open source
   (GPL-3.0, `github.com/Aidoku/Aidoku`); original source, the source SDK and the `.aix`
   specification have to be obtained from upstream, not from the binary.
2. **The exact `.aib` backup JSON schema.** Only the model names and Codable type names survive
   (`BackupManga`, `BackupChapter`, `BackupLibraryManga`, `BackupHistory`, `BackupCategory`,
   `BackupSource`, `BackupTrackItem`, `BackupUpdate`, `BackupReadingSession`, `BackupVocabEntry`,
   with top-level keys `version`, `date`, `manga`, `chapters`, `library`, `history`, `categories`,
   `sources`, `settings`, `tracking`, `updates`, `readingSessions`, `vocabulary`).
   The watch importer is deliberately tolerant (it accepts `library` or `libraryEntries`, and
   ignores unknown keys) so different Aidoku versions can be imported.
3. **Aidoku WASM ABI details.** The host imports are visible by name only.
4. **Tracker API credentials.** Aidoku's client IDs/secrets are not in the IPA in usable form and
   must not be copied anyway; users bring their own tokens.
5. **The iPhone-side WatchConnectivity companion.** The original app has none; the watch port
   implements the watch side of a documented protocol plus file/backup import, and clearly marks
   what requires an iPhone-side change.

## 4. Reuse strategy for the port

- Reimplement the *data model concepts* (manga, chapters, library, history, categories, trackers,
  reading sessions, updates) with the same identity semantics.
- Reimplement the *reader modes* that make sense on a watch: paged LTR/RTL, vertical webtoon,
  text pages for EPUB where practical, with zoom/auto-scroll/progress-sync options.
- Do **not** pretend to run the WASM source engine. Instead support:
  - local CBZ/EPUB libraries,
  - Komga/Kavita/Suwayomi HTTP sources,
  - Aidoku backup import for library/history/progress metadata,
  - WatchConnectivity for content and progress from a companion.
- Keep the tracker architecture and implement the four tracker clients with user-supplied tokens.

## 5. Method

`Aidoku.ipa` was unzipped and inspected: `Info.plist`, provisioning entitlements, `Aidoku.momd`
strings, `Localizable.strings`, the Mach-O symbol/string table and embedded frameworks.
No code was decompiled into source; conclusions are limited to what symbols and resources state.
